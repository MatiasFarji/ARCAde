import 'dart:io';

String demoAuthorizationPage({
  required String action,
  required bool gmail,
  required bool consent,
  required String language,
}) {
  final english = language == 'en';
  final service = gmail ? 'Gmail' : 'Google Drive';
  final title = consent
      ? (english
            ? 'Authorize simulated $service'
            : 'Autorizar $service simulado')
      : (english
            ? 'Choose the demo account'
            : 'Elegí la cuenta de demostración');
  final explanation = switch ((english, gmail)) {
    (true, true) => 'Allow ARCAde to simulate sending invoices.',
    (true, false) => 'Allow ARCAde to save and sync data in the demo.',
    (false, true) => 'Permití que ARCAde simule el envío de comprobantes.',
    (false, false) =>
      'Permití que ARCAde guarde y sincronice datos en la demo.',
  };
  final body = consent
      ? '''
  <div class="account"><span>${english ? 'Fictional account' : 'Cuenta ficticia'}</span><strong>demo@example.invalid</strong></div>
  <p>$explanation</p>
  <form method="post" action="$action">
    <button type="submit" name="decision" value="deny">${english ? 'Cancel' : 'Cancelar'}</button>
    <button class="primary" type="submit" name="decision" value="allow" autofocus>${english ? 'Authorize' : 'Autorizar'}</button>
  </form>
'''
      : '''
  <p>${english ? 'You’ll connect $service with a fictional account.' : 'Vas a vincular $service con una cuenta ficticia.'}</p>
  <a class="account" href="$action?step=permissions">
    <span>${english ? 'Demo account' : 'Cuenta de demostración'}</span><strong>demo@example.invalid</strong>
  </a>
''';
  return _demoPage(language: language, title: title, body: body);
}

String _demoPage({
  required String language,
  required String title,
  required String body,
}) =>
    '''
<!doctype html>
<html lang="$language">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>$title · ARCAde Demo</title>
<style>
  body{margin:0;min-height:100vh;display:grid;place-items:center;
       background:radial-gradient(ellipse at top,#dce8ff,#f1f4fa 65%);
       color:#182134;font:16px/1.5 system-ui,sans-serif}
  main{box-sizing:border-box;width:min(92vw,560px);padding:36px;background:#fff;
       border:1px solid #dae3f4;border-radius:24px;box-shadow:0 20px 60px #18213417}
  header{font-size:18px;font-weight:800;color:#214db4}
  header span{margin-left:8px;padding:3px 9px;border-radius:99px;
              background:#e8efff;font-size:13px;vertical-align:middle}
  h1{font-size:28px;line-height:1.2;margin:22px 0 14px}
  p{color:#425269}
  .account{display:grid;gap:3px;padding:14px 18px;margin-top:20px;
           border:1px solid #cfddf9;border-radius:14px;background:#f5f8ff;color:#173d95}
  .account span{font-size:13px;color:#425269}
  a.account{text-decoration:none}
  a.account:hover{background:#e8efff}
  form{display:flex;justify-content:end;gap:12px;margin-top:24px}
  button{font:inherit;font-weight:650;padding:9px 17px;border-radius:10px;
         border:1px solid #d3dcf0;background:#fff;color:#214db4;cursor:pointer}
  .primary{background:#214db4;color:#fff;border-color:#214db4}
  :focus-visible{outline:3px solid #7397eb;outline-offset:3px}
</style>
<main>
  <header>ARCAde <span>${language == 'en' ? 'Demo mode' : 'Modo demo'}</span></header>
  <h1>$title</h1>
  $body
</main>
</html>
''';

void setDemoBrowserHeaders(HttpResponse response) {
  response.headers
    ..set(HttpHeaders.cacheControlHeader, 'no-store')
    ..set('Referrer-Policy', 'no-referrer')
    ..set('X-Content-Type-Options', 'nosniff')
    ..set(
      'Content-Security-Policy',
      "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'",
    );
}

String demoCompletionPage(
  bool success, {
  required String language,
}) => _demoPage(
  language: language,
  title: switch ((language == 'en', success)) {
    (true, true) => 'Simulated authorization complete',
    (true, false) => 'Simulated authorization canceled',
    (false, true) => 'Autorización simulada completada',
    (false, false) => 'Autorización simulada cancelada',
  },
  body:
      '<p role="status">${language == 'en' ? 'Return to ARCAde to continue.' : 'Volvé a ARCAde para continuar.'}</p>',
);
