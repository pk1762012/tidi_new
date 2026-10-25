// Routes the PUBLIC pre-login key pair may call.
//
// Once a build carries the public pair (AQ_KEYS_PUBLIC=true), the servers
// refuse the app's own static `aq-encrypted-key` on every route NOT listed
// here (403 "Sign in to use this API"). A signed-in request uses the
// server-issued app-session token instead (AppSessionTokenService.dart); this
// list only decides which signed-in requests may still leave with the static
// token when no issued token can be obtained.
//
// Mirrors (keep in sync; the server lists are the authority):
//   - aq_backend_github middlewares/headerMiddleware.js PUBLIC_KEY_ALLOWED_ROUTES
//     ("/x/*" prefix, ":name" one segment, otherwise exact;
//     utilities/routePattern.js) minus middlewares/guestCheckoutPolicy.js
//     PRELOGIN_DENIED_ROUTES.
//   - ccxt-india crypto_utils.py PUBLIC_KEY_ALLOWED_ROUTES (regex, trailing
//     slash stripped).
//   - Alphab2bapp src/utils/publicPreloginRoutes.js (same lists).
// A route missing here only means a signed-in request to it fails visibly
// when no issued token is available; it never sends a token the server would
// refuse anyway.

const List<List<String>> kNodePublicRoutes = [
  ['GET', '/api/admin/frontend-config'],
  ['GET', '/api/adminControl/get-gst-config'],
  ['GET', '/api/adminControl/get-theme-settings'],
  ['GET', '/api/adminControl/get-testimonials'],
  ['GET', '/api/adminControl/get-social-media-handles'],
  ['GET', '/api/adminControl/get-payment-platform'],
  ['GET', '/api/get-landing-page'],
  ['GET', '/api/get-landing-page/*'],
  ['GET', '/api/admin/all/footer-link'],
  ['GET', '/api/admin/plan-categories/*'],
  ['GET', '/api/advisor-config-env/getConfig/*'],
  ['GET', '/api/payment-gateway/client-config'],
  ['GET', '/api/public/complaints/summary'],
  ['GET', '/api/public-pdfs/*'],
  ['GET', '/api/all-plans/specific-advisor/plan/*'],
  ['GET', '/api/all-plans/check-portfolio-plan/:modelName'],
  ['GET', '/api/admin/plan/:advisorName/:type/:user_email'],
  ['GET', '/api/admin/plan/detail/specific/:id/:user_email'],
  ['GET', '/api/admin/plan/landing/subscription/detail/specific/:id'],
  ['GET', '/api/model-portfolio/portfolios/strategy/:modelName'],
  ['GET', '/api/mf/public-models'],
  ['GET', '/api/livekit/webinars/list'],
  ['GET', '/api/livekit/webinars/:lessonId/public'],
  ['GET', '/api/app-advisor/get'],
  ['POST', '/api/user/save-contact'],
  ['POST', '/api/auth/check-provider'],
  ['POST', '/api/auth/send-password-reset'],
  ['POST', '/api/app-login/log'],
  ['POST', '/api/app-login/heartbeat'],
  ['POST', '/api/app-login/track-user'],
  ['POST', '/api/log-frontend-anomaly'],
  ['POST', '/api/checkout/session'],
];

const List<List<String>> kNodePreloginDeniedRoutes = [
  ['GET', '/api/admin/plan/detail/:id/advisor'],
];

final List<(String, RegExp)> kCcxtPublicRoutes = [
  ('POST', RegExp(r'^/misc/indices-previous-close$')),
  ('GET', RegExp(r'^/misc/videos$')),
  ('GET', RegExp(r'^/misc/pdfs$')),
  ('GET', RegExp(r'^/misc/s3/blogs-content$')),
  ('GET', RegExp(r'^/misc/expiry$')),
  ('GET', RegExp(r'^/comms/reco/best-performer-closed-advice/[^/]+/\d+$')),
  ('GET', RegExp(r'^/misc/data-fetcher$')),
  ('POST', RegExp(r'^/rebalance/v2/get-portfolio-performance$')),
];

/// Same semantics as aq_backend_github utilities/routePattern.js.
bool matchRoutePattern(String requestPath, String pattern) {
  if (pattern.endsWith('/*')) {
    final prefix = pattern.substring(0, pattern.length - 2);
    return requestPath == prefix || requestPath.startsWith('$prefix/');
  }
  if (!pattern.contains('/:')) return requestPath == pattern;
  final want = pattern.split('/');
  final got = requestPath.split('/');
  if (want.length != got.length) return false;
  for (var i = 0; i < want.length; i++) {
    if (want[i].startsWith(':')) {
      if (got[i].isEmpty) return false;
    } else if (want[i] != got[i]) {
      return false;
    }
  }
  return true;
}

/// Path of [url] below [base] ("https://h/" + "api/x?y" -> "/api/x"), or null.
String? pathBelow(String url, String? base) {
  if (base == null || base.isEmpty || !url.startsWith(base)) return null;
  var rest = url.substring(base.length).split('#').first.split('?').first;
  return '/$rest'.replaceAll(RegExp(r'/{2,}'), '/');
}

/// Is `method url` a route the public pre-login key may call?
bool isPublicPreloginRoute(
  String method,
  String url, {
  required String? nodeBase,
  required String? ccxtBase,
}) {
  try {
    var m = method.toUpperCase();
    if (m == 'HEAD') m = 'GET';
    final nodePath = pathBelow(url, nodeBase);
    if (nodePath != null) {
      bool hit(List<List<String>> list) =>
          list.any((r) => r[0] == m && matchRoutePattern(nodePath, r[1]));
      return !hit(kNodePreloginDeniedRoutes) && hit(kNodePublicRoutes);
    }
    final ccxtPath = pathBelow(url, ccxtBase);
    if (ccxtPath != null) {
      final p = ccxtPath.length > 1
          ? ccxtPath.replaceAll(RegExp(r'/+$'), '')
          : ccxtPath;
      return kCcxtPublicRoutes.any((r) => r.$1 == m && r.$2.hasMatch(p));
    }
    return false;
  } catch (_) {
    return false;
  }
}
