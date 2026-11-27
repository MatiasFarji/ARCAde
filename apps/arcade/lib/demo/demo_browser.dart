import 'dart:io';

String demoAuthorizationPage({
  required String action,
  required bool gmail,
  required bool consent,
}) =>
    '''
<!doctype html>
<html lang="es">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Autorizar en ARCAde Demo</title>
<style>
  body{margin:0;background:#eef2f8;color:#15223b;font:16px system-ui,sans-serif;
       min-height:100vh;display:grid;place-items:center}
  main{box-sizing:border-box;width:min(92vw,460px);padding:32px;background:#fff;
       border:1px solid #dbe2ef;border-radius:18px}
  h1{font-size:25px;margin:20px 0 12px}
  p{line-height:1.5;color:#425269}
  header{font-weight:750;color:#164a94}
  .account{padding:14px 0;border-top:1px solid #dbe2ef;border-bottom:1px solid #dbe2ef}
  form{display:flex;justify-content:end;gap:12px;margin-top:24px}
  button{font:inherit;padding:9px 16px;border-radius:8px;border:1px solid #ccd6e6;
         background:#fff;color:#164a94;cursor:pointer}
  button[type=submit][value=allow]{background:#164a94;color:#fff}
</style>
<main>
  <header>ARCAde Demo</header>
  ${consent ? '''
  <h1>Autorizar ${gmail ? 'Gmail' : 'Google Drive'} simulado</h1>
  <p class="account">Cuenta ficticia<br><strong>demo@example.invalid</strong></p>
  <p>${gmail ? 'Permitir que ARCAde simule el envío de comprobantes.' : 'Permitir que ARCAde guarde y sincronice datos en el directorio demo.'}</p>
  <form method="post" action="$action">
    <button type="submit" name="decision" value="deny">Cancelar</button>
    <button type="submit" name="decision" value="allow">Autorizar</button>
  </form>
''' : '''
  <h1>Elegí la cuenta de demostración</h1>
  <p>Vas a vincular ${gmail ? 'Gmail' : 'Google Drive'} con una cuenta ficticia.</p>
  <p class="account"><a href="$action?step=permissions">demo@example.invalid</a></p>
  <form method="post" action="$action">
    <button type="submit" name="decision" value="deny">Cancelar</button>
  </form>
'''}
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

String demoCompletionPage(bool success) =>
    '''
<!doctype html>
<html lang="es">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>ARCAde Demo</title>
<h1>${success ? 'Autorización simulada completada' : 'Autorización simulada cancelada'}</h1>
<p>Volvé a ARCAde para continuar.</p>
</html>
''';
