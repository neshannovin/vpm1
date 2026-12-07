# Third-party notices

Shavix is an independent project. It contains or uses:

| Component | Use in Shavix | License |
|---|---|---|
| [MasterDnsVPN](https://github.com/masterking32/MasterDnsVPN) by Amin Mahmoudi | DNS tunnel engine (`core/internal`), modified | MIT — original text in `core/LICENSE` |
| [tun2socks](https://github.com/xjasonlyu/tun2socks) by Jason Lyu | Android TUN → SOCKS bridge (Go module dependency) | MIT |
| [gVisor](https://gvisor.dev) netstack | used by tun2socks | Apache-2.0 |
| [Flutter](https://flutter.dev) and Dart packages (`shared_preferences`, `path_provider`, `qr_flutter`) | user interface | BSD-3-Clause |
| [Vazirmatn](https://github.com/rastikerdar/vazirmatn) by Saber Rastikerdar | UI font (downloaded at build time) | SIL OFL 1.1 |
| BurntSushi/toml, klauspost/compress, pierrec/lz4, golang.org/x/* | engine dependencies | MIT / BSD / Apache-2.0 |

**WhiteDNS Desktop** is source-available *proprietary* software. Its licence forbids
reusing its code, UI, assets or branding in another product, so **no WhiteDNS code,
design or assets are included in Shavix**. Shavix only shares the same open-source
MasterDnsVPN engine heritage; every Shavix layer (supervisor, instant DNS, FakeDNS,
scanner, sidecar, Android service and the Flutter UI) was written independently.
