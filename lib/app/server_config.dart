const String kServerBaseUrl = 'https://pushserver-nu.vercel.app';

/// WhatsApp link for support.
const String kSupportWhatsapp = 'https://wa.me/923130600519';

/// App download link shared with parents.
const String kAppDownloadLink = 'https://play.google.com/store/apps/details?id=com.your.app';

/// Whether the push server URL has been configured.
bool get isPushServerConfigured =>
    kServerBaseUrl.startsWith('https://') && !kServerBaseUrl.contains('YOUR');