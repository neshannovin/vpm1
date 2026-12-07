// Package httpproxy is a small HTTP/HTTPS (CONNECT) proxy that forwards every
// request through the engine's local SOCKS5 listener. Many Windows apps only
// honour an HTTP system proxy, so this bridge makes the tunnel system-wide.
// Host names are passed to SOCKS as domains: no local DNS lookups (no leaks).
// MIT License.
package httpproxy

import (
	"bufio"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Server is a running bridge.
type Server struct {
	ln        net.Listener
	socksAddr string
	user      string
	pass      string
	wg        sync.WaitGroup
	closeOnce sync.Once
	connsMu   sync.Mutex
	conns     map[net.Conn]struct{}
}

// Start listens on listenAddr and forwards to socksAddr.
func Start(listenAddr, socksAddr, user, pass string) (*Server, error) {
	ln, err := net.Listen("tcp", listenAddr)
	if err != nil {
		return nil, err
	}
	s := &Server{ln: ln, socksAddr: socksAddr, user: user, pass: pass, conns: map[net.Conn]struct{}{}}
	s.wg.Add(1)
	go s.acceptLoop()
	return s, nil
}

// Addr returns the bound address.
func (s *Server) Addr() string { return s.ln.Addr().String() }

// Close stops the listener and all active connections.
func (s *Server) Close() {
	s.closeOnce.Do(func() {
		_ = s.ln.Close()
		s.connsMu.Lock()
		for c := range s.conns {
			_ = c.Close()
		}
		s.connsMu.Unlock()
		s.wg.Wait()
	})
}

func (s *Server) track(c net.Conn, add bool) {
	s.connsMu.Lock()
	if add {
		s.conns[c] = struct{}{}
	} else {
		delete(s.conns, c)
	}
	s.connsMu.Unlock()
}

func (s *Server) acceptLoop() {
	defer s.wg.Done()
	for {
		c, err := s.ln.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return
			}
			time.Sleep(50 * time.Millisecond)
			continue
		}
		s.wg.Add(1)
		go func() {
			defer s.wg.Done()
			s.track(c, true)
			defer s.track(c, false)
			defer c.Close()
			s.handle(c)
		}()
	}
}

func (s *Server) handle(client net.Conn) {
	_ = client.SetReadDeadline(time.Now().Add(30 * time.Second))
	reader := bufio.NewReader(client)
	req, err := http.ReadRequest(reader)
	if err != nil {
		return
	}
	_ = client.SetReadDeadline(time.Time{})

	if req.Method == http.MethodConnect {
		target := req.Host
		if !strings.Contains(target, ":") {
			target += ":443"
		}
		upstream, err := DialSOCKS5(context.Background(), s.socksAddr, target, s.user, s.pass)
		if err != nil {
			_, _ = io.WriteString(client, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
			return
		}
		s.track(upstream, true)
		defer s.track(upstream, false)
		defer upstream.Close()
		_, _ = io.WriteString(client, "HTTP/1.1 200 Connection Established\r\nProxy-Agent: Shavix\r\n\r\n")
		// Bytes the client pipelined after the CONNECT head.
		if n := reader.Buffered(); n > 0 {
			buffered, _ := reader.Peek(n)
			if _, err := upstream.Write(buffered); err != nil {
				return
			}
			_, _ = reader.Discard(n)
		}
		pipe(client, upstream)
		return
	}

	if req.URL == nil || req.URL.Host == "" {
		_, _ = io.WriteString(client, "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n")
		return
	}
	host := req.URL.Host
	if !strings.Contains(host, ":") {
		host += ":80"
	}
	upstream, err := DialSOCKS5(context.Background(), s.socksAddr, host, s.user, s.pass)
	if err != nil {
		_, _ = io.WriteString(client, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
		return
	}
	s.track(upstream, true)
	defer s.track(upstream, false)
	defer upstream.Close()

	for _, h := range []string{"Proxy-Connection", "Proxy-Authorization", "Proxy-Authenticate", "Keep-Alive", "Te", "Trailer", "Upgrade"} {
		req.Header.Del(h)
	}
	// One request per upstream connection keeps the bridge simple and
	// correct when a browser reuses the proxy socket for another host.
	req.Close = true
	req.Header.Set("Connection", "close")
	req.RequestURI = ""
	if err := req.Write(upstream); err != nil {
		return
	}
	_, _ = io.Copy(client, upstream)
}

func pipe(a, b net.Conn) {
	done := make(chan struct{}, 2)
	cp := func(dst, src net.Conn) {
		_, _ = io.Copy(dst, src)
		if tcp, ok := dst.(*net.TCPConn); ok {
			_ = tcp.CloseWrite()
		}
		done <- struct{}{}
	}
	go cp(a, b)
	go cp(b, a)
	<-done
	// Give the other direction a moment to flush, then tear down.
	select {
	case <-done:
	case <-time.After(30 * time.Second):
	}
}

// DialSOCKS5 opens a CONNECT tunnel through a SOCKS5 server. target is
// host:port; host names are sent as domains (remote resolution).
func DialSOCKS5(ctx context.Context, socksAddr, target, user, pass string) (net.Conn, error) {
	host, portText, err := net.SplitHostPort(target)
	if err != nil {
		return nil, err
	}
	port, err := strconv.Atoi(portText)
	if err != nil || port <= 0 || port > 65535 {
		return nil, fmt.Errorf("invalid port %q", portText)
	}
	d := net.Dialer{Timeout: 10 * time.Second}
	conn, err := d.DialContext(ctx, "tcp", socksAddr)
	if err != nil {
		return nil, err
	}
	// The tunnel may need several seconds to set up a stream.
	_ = conn.SetDeadline(time.Now().Add(90 * time.Second))
	fail := func(e error) (net.Conn, error) {
		_ = conn.Close()
		return nil, e
	}
	methods := []byte{0x05, 0x01, 0x00}
	if user != "" {
		methods = []byte{0x05, 0x01, 0x02}
	}
	if _, err := conn.Write(methods); err != nil {
		return fail(err)
	}
	var sel [2]byte
	if _, err := io.ReadFull(conn, sel[:]); err != nil {
		return fail(err)
	}
	if sel[0] != 0x05 || sel[1] == 0xFF {
		return fail(errors.New("socks5: no acceptable auth method"))
	}
	if sel[1] == 0x02 {
		if len(user) > 255 || len(pass) > 255 {
			return fail(errors.New("socks5: credentials too long"))
		}
		auth := []byte{0x01, byte(len(user))}
		auth = append(auth, user...)
		auth = append(auth, byte(len(pass)))
		auth = append(auth, pass...)
		if _, err := conn.Write(auth); err != nil {
			return fail(err)
		}
		var st [2]byte
		if _, err := io.ReadFull(conn, st[:]); err != nil {
			return fail(err)
		}
		if st[1] != 0x00 {
			return fail(errors.New("socks5: authentication failed"))
		}
	}
	req := []byte{0x05, 0x01, 0x00}
	if ip := net.ParseIP(host); ip != nil {
		if ip4 := ip.To4(); ip4 != nil {
			req = append(req, 0x01)
			req = append(req, ip4...)
		} else {
			req = append(req, 0x04)
			req = append(req, ip.To16()...)
		}
	} else {
		if len(host) > 255 {
			return fail(errors.New("socks5: host name too long"))
		}
		req = append(req, 0x03, byte(len(host)))
		req = append(req, host...)
	}
	req = binary.BigEndian.AppendUint16(req, uint16(port))
	if _, err := conn.Write(req); err != nil {
		return fail(err)
	}
	var head [4]byte
	if _, err := io.ReadFull(conn, head[:]); err != nil {
		return fail(err)
	}
	if head[1] != 0x00 {
		return fail(fmt.Errorf("socks5: connect failed (code %d)", head[1]))
	}
	var skip int
	switch head[3] {
	case 0x01:
		skip = 4
	case 0x04:
		skip = 16
	case 0x03:
		var l [1]byte
		if _, err := io.ReadFull(conn, l[:]); err != nil {
			return fail(err)
		}
		skip = int(l[0])
	default:
		return fail(errors.New("socks5: bad reply address type"))
	}
	if _, err := io.CopyN(io.Discard, conn, int64(skip+2)); err != nil {
		return fail(err)
	}
	_ = conn.SetDeadline(time.Time{})
	return conn, nil
}
