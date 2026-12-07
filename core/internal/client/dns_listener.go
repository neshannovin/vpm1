// ==============================================================================
// MasterDnsVPN
// Author: MasterkinG32
// Github: https://github.com/masterking32
// Year: 2026
// ==============================================================================
package client

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"sync"
	"time"

	"shavix-core/internal/arq"
	Enums "shavix-core/internal/enums"
	"shavix-core/internal/netutil"
	VpnProto "shavix-core/internal/vpnproto"
)

type dnsFragmentKey struct {
	SessionID   uint8
	SequenceNum uint16
}

type DNSListener struct {
	client   *Client
	conn     *net.UDPConn
	stopChan chan struct{}
	stopOnce sync.Once
}

func NewDNSListener(c *Client) *DNSListener {
	return &DNSListener{
		client:   c,
		stopChan: make(chan struct{}),
	}
}

func (l *DNSListener) Start(ctx context.Context, ip string, port int) error {
	addr, err := net.ResolveUDPAddr("udp", fmt.Sprintf("%s:%d", ip, port))
	if err != nil {
		return err
	}
	// App-facing local socket. protectControl is for upstream sockets only.
	conn, err := net.ListenUDP("udp", addr)
	if err != nil {
		return err
	}
	l.conn = conn

	l.client.log.Infof("🚀 <green>DNS server is listening on <cyan>%s:%d</cyan></green>", ip, port)
	actualPort := port
	if localAddr, ok := conn.LocalAddr().(*net.UDPAddr); ok && localAddr != nil && localAddr.Port > 0 {
		actualPort = localAddr.Port
	}

	if hint := netutil.FormatListenHint(ip, actualPort); hint != "" {
		l.client.log.Infof("🌐 <green>DNS Server %s</green>", hint)
	}

	go func() {
		buf := make([]byte, 4096)
		for {
			n, peerAddr, err := l.conn.ReadFromUDP(buf)
			if err != nil {
				if errors.Is(err, net.ErrClosed) {
					return
				}
				select {
				case <-l.stopChan:
					return
				case <-ctx.Done():
					return
				default:
					if dnsListenerShouldRetryRead(err) {
						time.Sleep(100 * time.Millisecond)
						continue
					}
					if l.client != nil && l.client.log != nil {
						l.client.log.Warnf("⚠️ <yellow>DNS listener stopped after read error: %v</yellow>", err)
					}
					return
				}
			}
			// Copy data for the handler to prevent overwrite race condition
			dataCopy := make([]byte, n)
			copy(dataCopy, buf[:n])
			go l.handleQuery(ctx, dataCopy, peerAddr)
		}
	}()

	return nil
}

func dnsListenerShouldRetryRead(err error) bool {
	if err == nil {
		return false
	}
	var netErr net.Error
	if errors.As(err, &netErr) {
		if netErr.Timeout() {
			return true
		}
		type temporary interface {
			Temporary() bool
		}
		if tempErr, ok := any(netErr).(temporary); ok && tempErr.Temporary() {
			return true
		}
	}
	return false
}

func (l *DNSListener) Stop() {
	if l == nil {
		return
	}
	l.stopOnce.Do(func() {
		close(l.stopChan)
		if l.conn != nil {
			_ = l.conn.Close()
			l.conn = nil
		}
	})
}

// handleQuery manages incoming DNS queries by checking the local cache or redirecting to the tunnel.
func (l *DNSListener) handleQuery(ctx context.Context, data []byte, addr *net.UDPAddr) {
	if l.client == nil {
		return
	}

	l.client.ProcessDNSQuery(data, addr, func(resp []byte) {
		if l.conn != nil {
			_, _ = l.conn.WriteToUDP(resp, addr)
		}
	})
}

// DNS Cache Persistence Methods

func (c *Client) hasPersistableLocalDNSCache() bool {
	return c != nil &&
		c.localDNSCache != nil &&
		c.localDNSCachePersist &&
		c.localDNSCachePath != ""
}

func (c *Client) ensureLocalDNSCacheLoaded() {
	if !c.hasPersistableLocalDNSCache() {
		return
	}

	c.localDNSCacheLoadOnce.Do(func() {
		c.loadLocalDNSCache()
	})
}

func (c *Client) ensureLocalDNSCachePersistence(ctx context.Context) {
	if !c.hasPersistableLocalDNSCache() {
		return
	}

	c.ensureLocalDNSCacheLoaded()
	c.localDNSCacheFlushOnce.Do(func() {
		go c.runLocalDNSCacheFlushLoop(ctx)
	})
}

func (c *Client) loadLocalDNSCache() {
	if !c.hasPersistableLocalDNSCache() {
		return
	}

	loaded, err := c.localDNSCache.LoadFromFile(c.localDNSCachePath, time.Now())
	if err != nil {
		if c.log != nil {
			c.log.Warnf("💾 <yellow>Local DNS Cache <red>Load Failed:</red> %v</yellow>", err)
		}
		if removeErr := os.Remove(c.localDNSCachePath); removeErr != nil && !os.IsNotExist(removeErr) && c.log != nil {
			c.log.Warnf("💾 <yellow>Local DNS Cache <red>Purge Failed:</red> %v</yellow>", removeErr)
		}
		return
	}

	if loaded > 0 && c.log != nil {
		c.log.Infof("💾 <green>Local DNS Cache Loaded: <cyan>%d</cyan> records.</green>", loaded)
	}
}

func (c *Client) flushLocalDNSCache() {
	if !c.hasPersistableLocalDNSCache() {
		return
	}

	saved, err := c.localDNSCache.SaveToFile(c.localDNSCachePath, time.Now())
	if err != nil {
		if c.log != nil {
			c.log.Warnf("💾 <yellow>Local DNS Cache <red>Flush Failed:</red> %v</yellow>", err)
		}
		return
	}

	if saved > 0 && c.log != nil {
		c.log.Debugf("💾 <green>Local DNS Cache Flushed: <cyan>%d</cyan> records.</green>", saved)
	}
}

func (c *Client) runLocalDNSCacheFlushLoop(ctx context.Context) {
	if !c.hasPersistableLocalDNSCache() {
		return
	}

	ticker := time.NewTicker(c.localDNSCacheFlushTick)
	defer ticker.Stop()
	defer c.flushLocalDNSCache()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			c.flushLocalDNSCache()
		}
	}
}

func (c *Client) HandleDNSQueryAck(packet VpnProto.Packet) error {
	c.streamsMu.RLock()
	s0, ok := c.active_streams[0]
	c.streamsMu.RUnlock()

	if ok && s0 != nil {
		if arqObj, ok := s0.Stream.(*arq.ARQ); ok {
			arqObj.HandleAckPacket(packet.PacketType, packet.SequenceNum, packet.FragmentID)
		}
	}
	return nil
}

func (c *Client) dispatchDNSQueryToTunnel(query []byte) {
	if !c.SessionReady() {
		return
	}

	c.streamsMu.RLock()
	s0, ok := c.active_streams[0]
	c.streamsMu.RUnlock()

	if !ok || s0 == nil {
		return
	}

	arqObj, ok := s0.Stream.(*arq.ARQ)
	if !ok {
		return
	}

	// Calculate target MTU for fragments
	fragments := fragmentPayload(query, c.syncedUploadMTU)
	total := uint8(len(fragments))

	// Generate a unique sequence number for this DNS query
	sn := uint16(c.mtuProbeCounter.Add(1) & 0xFFFF)

	for i, frag := range fragments {
		fragID := uint8(i)

		// Send via ARQ as a control packet
		arqObj.SendControlPacketWithTTL(Enums.PACKET_DNS_QUERY_REQ, sn, fragID, total, frag, Enums.DefaultPacketPriority(Enums.PACKET_DNS_QUERY_REQ), true, nil, 0)
	}
}
