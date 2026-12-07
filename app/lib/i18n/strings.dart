/// Minimal, dependency-free localisation. Persian first, English second.
class S {
  S(this.lang);
  final String lang;
  bool get isFa => lang == 'fa';

  static const Map<String, List<String>> _t = {
    // key: [fa, en]
    'app': ['شاویکس', 'Shavix'],
    'tagline': ['تونل DNS سریع، پایدار و هوشمند', 'Fast, stable & smart DNS tunnel'],
    'home': ['خانه', 'Home'],
    'profiles': ['پروفایل‌ها', 'Profiles'],
    'scanner': ['اسکنر', 'Scanner'],
    'logs': ['گزارش‌ها', 'Logs'],
    'settings': ['تنظیمات', 'Settings'],
    'connect': ['اتصال', 'Connect'],
    'disconnect': ['قطع اتصال', 'Disconnect'],
    'idle': ['آماده', 'Ready'],
    'connecting': ['در حال اتصال…', 'Connecting…'],
    'connected': ['متصل', 'Connected'],
    'reconnecting': ['اتصال مجدد…', 'Reconnecting…'],
    'stopping': ['در حال توقف…', 'Stopping…'],
    'error': ['خطا', 'Error'],
    'tapToConnect': ['برای اتصال لمس کنید', 'Tap to connect'],
    'noProfile': ['ابتدا یک پروفایل بسازید', 'Create a profile first'],
    'download': ['دانلود', 'Download'],
    'upload': ['آپلود', 'Upload'],
    'health': ['سلامت', 'Health'],
    'latency': ['تأخیر', 'Latency'],
    'loss': ['اتلاف', 'Loss'],
    'uptime': ['مدت اتصال', 'Uptime'],
    'resolvers': ['ریزالورها', 'Resolvers'],
    'activePaths': ['مسیرهای فعال', 'Active paths'],
    'mtu': ['MTU آپلود/دانلود', 'MTU up/down'],
    'dnsTurbo': ['DNS توربو', 'Turbo DNS'],
    'cacheHit': ['نرخ کش', 'Cache hit'],
    'constellation': ['صورت‌فلکی ریزالورها', 'Resolver constellation'],
    'traffic': ['ترافیک زنده', 'Live traffic'],
    'restarts': ['خودترمیمی', 'Self-heals'],
    'preset': ['حالت', 'Preset'],
    'mode': ['نوع اتصال', 'Connection mode'],
    'modeVpn': ['VPN کامل (کل دستگاه)', 'Full VPN (whole device)'],
    'modeProxy': ['فقط پراکسی (SOCKS/HTTP)', 'Proxy only (SOCKS/HTTP)'],
    'systemProxy': ['تنظیم خودکار پراکسی ویندوز', 'Set Windows system proxy'],
    'addProfile': ['پروفایل جدید', 'New profile'],
    'import': ['وارد کردن', 'Import'],
    'importHint': ['لینک shavix:// یا JSON یا کانفیگ MasterDnsVPN را جای‌گذاری کنید', 'Paste a shavix:// link, JSON or a MasterDnsVPN config'],
    'importFail': ['قابل شناسایی نبود', 'Could not recognise it'],
    'imported': ['وارد شد', 'Imported'],
    'share': ['اشتراک‌گذاری', 'Share'],
    'copyLink': ['کپی لینک', 'Copy link'],
    'copied': ['کپی شد', 'Copied'],
    'edit': ['ویرایش', 'Edit'],
    'delete': ['حذف', 'Delete'],
    'duplicate': ['تکثیر', 'Duplicate'],
    'save': ['ذخیره', 'Save'],
    'cancel': ['انصراف', 'Cancel'],
    'name': ['نام', 'Name'],
    'domains': ['دامنه‌های تونل (با کاما)', 'Tunnel domains (comma separated)'],
    'key': ['کلید رمزنگاری', 'Encryption key'],
    'encryption': ['روش رمزنگاری', 'Encryption method'],
    'resolverList': ['فهرست ریزالورها (هر خط یکی، CIDR مجاز)', 'Resolvers (one per line, CIDR allowed)'],
    'socksPort': ['پورت SOCKS5', 'SOCKS5 port'],
    'httpPort': ['پورت HTTP (۰ = خاموش)', 'HTTP port (0 = off)'],
    'fakeDns': ['FakeDNS توربو (صفر-تأخیر در حالت VPN)', 'Turbo FakeDNS (zero-RTT in VPN mode)'],
    'localDns': ['سرور DNS محلی', 'Local DNS server'],
    'advanced': ['تنظیمات پیشرفته موتور (JSON)', 'Advanced engine overrides (JSON)'],
    'advancedHint': ['مثال: {"ARQ_WINDOW_SIZE": 900}', 'e.g. {"ARQ_WINDOW_SIZE": 900}'],
    'strategy': ['استراتژی توزیع بار', 'Balancing strategy'],
    'duplication': ['تکثیر بسته', 'Packet duplication'],
    'default': ['پیش‌فرض حالت', 'Preset default'],
    'auto': ['خودکار (خودترمیم)', 'Auto (self-healing)'],
    'balanced': ['متعادل', 'Balanced'],
    'turbo': ['توربو', 'Turbo'],
    'survival': ['بقا (شبکه سخت)', 'Survival (hostile net)'],
    'stealth': ['کم‌صدا', 'Stealth'],
    'presetHelp': ['خودکار با «متعادل» شروع می‌کند و در شبکه‌های سخت خودش به «بقا» می‌رود.', 'Auto starts Balanced and escalates to Survival on hostile networks.'],
    'scan': ['شروع اسکن', 'Start scan'],
    'stopScan': ['توقف اسکن', 'Stop scan'],
    'scanHelp': ['هر ریزالور با تست واقعی تونل و MTU سنجیده می‌شود، نه فقط پینگ.', 'Each resolver is tested with a real tunnel + MTU probe, not just a ping.'],
    'scanApply': ['استفاده از ریزالورهای سالم', 'Use healthy resolvers'],
    'scanApplied': ['فهرست ریزالورها به‌روز شد', 'Resolver list updated'],
    'working': ['سالم', 'Working'],
    'failed': ['ناموفق', 'Failed'],
    'theme': ['پوسته', 'Theme'],
    'language': ['زبان', 'Language'],
    'splitTunnel': ['تونل انتخابی برنامه‌ها', 'Per-app split tunnel'],
    'splitOff': ['همه برنامه‌ها', 'All apps'],
    'splitInclude': ['فقط برنامه‌های انتخابی', 'Only selected apps'],
    'splitExclude': ['همه به‌جز انتخابی‌ها', 'All except selected'],
    'chooseApps': ['انتخاب برنامه‌ها', 'Choose apps'],
    'search': ['جستجو', 'Search'],
    'clear': ['پاک کردن', 'Clear'],
    'autoScroll': ['دنبال کردن', 'Follow'],
    'about': ['درباره', 'About'],
    'aboutText': ['شاویکس بر پایه هسته متن‌باز MasterDnsVPN (MIT) ساخته شده است.', 'Shavix is built on the open-source MasterDnsVPN core (MIT).'],
    'vpnDenied': ['مجوز VPN داده نشد', 'VPN permission denied'],
    'confirmDelete': ['این پروفایل حذف شود؟', 'Delete this profile?'],
    'empty': ['هنوز چیزی اینجا نیست', 'Nothing here yet'],
    'haptics': ['بازخورد لمسی', 'Haptic feedback'],
    'motion': ['انیمیشن پس‌زمینه', 'Background motion'],
    'required': ['الزامی', 'Required'],
    'select': ['انتخاب', 'Select'],
    'active': ['فعال', 'Active'],
    'standby': ['رزرو', 'Standby'],
  };

  String t(String key) {
    final v = _t[key];
    if (v == null) return key;
    return isFa ? v[0] : v[1];
  }

  String state(String s) => t(s);

  /// Persian digits for a native feel.
  String n(Object value) {
    final s = '$value';
    if (!isFa) return s;
    const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    final b = StringBuffer();
    for (final c in s.split('')) {
      final d = int.tryParse(c);
      b.write(d == null ? c : fa[d]);
    }
    return b.toString();
  }
}
