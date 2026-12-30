<# :
@echo off
set "SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SELF,[Text.Encoding]::UTF8); $i=$t.IndexOf([string][char]10+'#'+'HTML#',[StringComparison]::Ordinal); & ([ScriptBlock]::Create($t.Substring(0,$i))) -Html $t.Substring($t.IndexOf([char]10,$i+1)+1)"
pause
exit /b
#>
# Puente local: sirve la pagina y reenvia a Bitcoin Core SOLO llamadas de lectura
param([string]$Html, [int]$Port = 8400)
$ErrorActionPreference = 'Stop'
$allowed = 'getblockcount','getbestblockhash','getblockhash','getblockheader','getblock','getblockstats','getblockchaininfo','getnetworkhashps','getrawmempool','getrawtransaction','gettxout','gettxspendingprevout'
$nodo = @{}

function Invoke-Core($n, [string]$body, [int]$ms = 120000) {
  $auth = $n.auth
  if (-not $auth) { $auth = (Get-Content -LiteralPath "$($n.dir)\.cookie" -Raw).Trim() }
  $w = [Net.HttpWebRequest]::Create($n.url)
  $w.Method = 'POST'; $w.ContentType = 'application/json'; $w.Proxy = $null; $w.Timeout = $ms; $w.AllowAutoRedirect = $false
  $w.Headers['Authorization'] = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($auth))
  $d = [Text.Encoding]::UTF8.GetBytes($body)
  $s = $w.GetRequestStream(); $s.Write($d, 0, $d.Length); $s.Close()
  try { return $w.GetResponse() } catch { $e = $_.Exception; if ($e.InnerException) { $e = $e.InnerException }; if (-not $e.Response) { throw }; return $e.Response }
}

# Prueba los datos escritos en la pagina; devuelve '' si Core contesta
function Set-Nodo($cfg) {
  $ip = "$($cfg.ip)".Trim(); if (-not $ip) { $ip = '127.0.0.1' }
  $puerto = "$($cfg.puerto)".Trim(); if (-not $puerto) { $puerto = '8332' }
  if ($ip -notmatch '^[A-Za-z0-9.-]+$' -or $puerto -notmatch '^\d{1,5}$') { return 'IP o puerto no válidos.' }
  $url = "http://$($ip):$puerto/"
  if ($cfg.usuario) { $lista = @(@{url=$url; auth="$($cfg.usuario):$($cfg.clave)"}) }
  elseif ($ip -ne '127.0.0.1' -and $ip -ne 'localhost') { return 'Para un nodo en otro equipo escribe usuario y contraseña RPC.' }
  else {
    $dirs = @("$env:LOCALAPPDATA\Bitcoin", "$env:APPDATA\Bitcoin")
    $c = "$($cfg.carpeta)".Trim().Trim('"'); if ($c) { $dirs = @($c) }
    $lista = @($dirs | Where-Object { Test-Path -LiteralPath "$_\.cookie" } | ForEach-Object { @{url=$url; dir=$_} })
    if (-not $lista) { return 'No encuentro el archivo .cookie. Abre Bitcoin Core o revisa la carpeta de datos.' }
  }
  foreach ($n in $lista) {
    try { $res = Invoke-Core $n '{"id":1,"method":"getblockcount","params":[]}' 8000; $code = [int]$res.StatusCode; $res.Close() }
    catch { $msg = "No puedo conectar con $($ip):$puerto. Revisa que Core esté abierto."; continue }
    if ($code -eq 200) { $nodo.url = $n.url; $nodo.auth = $n.auth; $nodo.dir = $n.dir; return '' }
    if ($code -eq 401 -or $code -eq 403) { $msg = 'Core rechaza el acceso: revisa carpeta, usuario, contraseña o rpcallowip.' }
    else { $msg = "Core responde HTTP $code. Si acaba de arrancar, espera y reintenta." }
  }
  return $msg
}

$l = $null
foreach ($p in $Port..($Port + 5)) {
  $h = New-Object System.Net.HttpListener
  $h.Prefixes.Add("http://localhost:$p/")
  try { $h.Start(); $l = $h; $Port = $p; break } catch { Write-Host "El puerto $p esta ocupado." }
}
if (-not $l) { Write-Host 'Cierra las otras ventanas del puente y vuelve a probar.'; return }
Write-Host "Puente listo en http://localhost:$Port/  (cierra esta ventana para salir)"
Start-Process "http://localhost:$Port/"
while ($l.IsListening) {
  $c = $l.GetContext(); $q = $c.Request; $r = $c.Response
  try {
    $path = $q.Url.AbsolutePath
    if ($q.HttpMethod -eq 'GET' -and $path -eq '/') {
      $b = [Text.Encoding]::UTF8.GetBytes($Html)
      $r.ContentType = 'text/html; charset=utf-8'; $r.OutputStream.Write($b, 0, $b.Length)
    } elseif ($q.HttpMethod -ne 'POST' -or $q.ContentType -notlike 'application/json*' -or $q.Headers['Origin'] -ne "http://localhost:$Port") {
      $r.StatusCode = 403   # solo la pagina de este puente puede pedir cosas
    } else {
      $body = (New-Object IO.StreamReader($q.InputStream, [Text.Encoding]::UTF8)).ReadToEnd()
      $data = $body | ConvertFrom-Json
      if ($path -eq '/nodo') {
        $err = Set-Nodo $data
        if ($err) { Write-Host $err } else { Write-Host "Conectado a Core en $($nodo.url)" }
        $b = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json @{ error = $err }))
        $r.ContentType = 'application/json'; $r.OutputStream.Write($b, 0, $b.Length)
      } elseif ($path -ne '/rpc' -or $allowed -notcontains $data.method) { $r.StatusCode = 403 }
      elseif (-not $nodo.url) { $r.StatusCode = 503 }
      else {
        $res = Invoke-Core $nodo $body
        $r.StatusCode = [int]$res.StatusCode; $r.ContentType = 'application/json'
        $res.GetResponseStream().CopyTo($r.OutputStream); $res.Close()
      }
    }
  } catch { Write-Host $_.Exception.Message; try { $r.StatusCode = 502 } catch {} }
  try { $r.Close() } catch {}
}

#HTML#
<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><title>Bitcoin · El barco que ancla el pasado</title>
<meta name="claude:search" content="Escena pixel art de la blockchain de Bitcoin como un barco industrial acorazado. Marineros (mining pools) echan carbón a las calderas, una red recoge peces brillantes (mempool), se pesan y se cambian por oro, una prensa sella un cofre que se arroja con una cadena pesada y forma un rastro en el fondo del mar. Se explora arrastrando y con zoom.">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<style>
:root{--bg:#02030a;--ui:rgba(255,255,255,.88);--uit:#10213f;box-sizing:border-box;padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){--ui:rgba(16,24,48,.9);--uit:#f2f6ff}}
:root[data-theme="dark"]{--ui:rgba(16,24,48,.9);--uit:#f2f6ff}
html,body{height:100%;margin:0;background:var(--bg);overflow:hidden}
canvas{display:block;width:100%;height:100%;touch-action:none;cursor:grab}
#ui{position:absolute;left:0;right:0;bottom:calc(10px + env(safe-area-inset-bottom,0px));display:flex;gap:6px;justify-content:center;flex-wrap:wrap;padding:0 8px}
button{font:700 12px "Courier New",monospace;background:var(--ui);color:var(--uit);border:2px solid #0006;border-radius:4px;padding:8px 9px}
#rmp{position:fixed;inset:0;z-index:9;display:none;place-items:center;padding:14px;background:rgba(2,3,10,.55);-webkit-backdrop-filter:blur(2px);backdrop-filter:blur(2px);overflow:auto}
#rmp.on{display:grid}
#rmc{box-sizing:border-box;width:min(760px,100%);max-height:84vh;overflow:auto;background:rgba(8,12,22,.95);color:#dfe7f2;border:2px solid #2a323f;border-radius:6px;padding:14px 16px 18px;font:400 12.5px/1.55 "Courier New",monospace;box-shadow:0 18px 50px #0009}
#rmc h2{margin:0 0 8px;font:700 15px/1.2 "Courier New",monospace;color:#ffd23f;letter-spacing:.5px}
#rmc h3{margin:14px 0 6px;font:700 12px/1.2 "Courier New",monospace;color:#8dffd0;text-transform:uppercase;letter-spacing:.6px;border-top:1px solid #1e2633;padding-top:9px}
#rmc p{margin:0 0 7px}
#rmc b{color:#fff}
#rmc i{color:#9fb0c4}
#rmc code{color:#ffd7a8;background:#171e2b;padding:0 2px;border-radius:2px}
#rmc .foot{margin-top:12px;color:#8fa3b8}
.rmh{position:sticky;top:-14px;z-index:2;display:flex;align-items:flex-start;justify-content:space-between;gap:10px;margin:0 0 8px;padding:4px 0 8px;background:rgba(8,12,22,.98)}
#rmc .rmh h2{margin:0}
#rmx{flex:none}
#h{position:absolute;top:calc(10px + env(safe-area-inset-top,0px));left:50%;transform:translateX(-50%);font:700 12px "Courier New",monospace;background:var(--ui);color:var(--uit);padding:6px 10px;border-radius:4px;transition:opacity 1s;text-align:center;width:max-content;max-width:min(90%,calc(100% - 320px))}
#topr{position:fixed;top:calc(10px + env(safe-area-inset-top,0px));right:10px;z-index:8;display:flex;align-items:center;gap:7px}
#dn{width:42px;height:42px;padding:0;font:700 21px/1 "Courier New",monospace;background:rgba(8,12,22,.84);color:#dfe7f2;border:2px solid #2a323f;border-radius:50%;display:grid;place-items:center;box-shadow:0 4px 14px #0007;-webkit-backdrop-filter:blur(2px);backdrop-filter:blur(2px);transition:background .35s,color .35s,border-color .35s,transform .12s}
#dn:active{transform:scale(.94)}
#dn.day{background:rgba(50,38,14,.86);color:#ffd23f;border-color:#8a6a2a}
#dm{height:42px;padding:0 10px;display:flex;align-items:center;gap:6px;font:700 10px/1 "Courier New",monospace;letter-spacing:.45px;background:rgba(8,12,22,.84);color:#ffd98a;border:2px solid #5e4a20;border-radius:999px;box-shadow:0 4px 14px #0007;-webkit-backdrop-filter:blur(2px);backdrop-filter:blur(2px);transition:background .35s,color .35s,border-color .35s,transform .12s}
#dm:active{transform:scale(.96)}
#dm .dot{width:6px;height:6px;border-radius:50%;background:#ffd23f;box-shadow:0 0 7px #ffd23f99}
#dm.real{color:#8dffd0;border-color:#2d6c55;background:rgba(7,24,19,.88)}
#dm.real .dot{background:#8dffd0;box-shadow:0 0 7px #8dffd099}
#datawait{position:fixed;left:50%;top:50%;transform:translate(-50%,-50%);z-index:7;display:none;width:min(360px,calc(100% - 32px));box-sizing:border-box;padding:12px 14px;background:rgba(8,12,22,.92);border:2px solid #2a323f;border-radius:6px;color:#dfe7f2;font:400 11px/1.45 "Courier New",monospace;text-align:center;box-shadow:0 16px 44px #0009;pointer-events:none}
#datawait.on{display:block}
#datawait b{display:block;margin-bottom:4px;color:#8dffd0;font:700 12px/1.2 "Courier New",monospace;letter-spacing:.8px}
#datawait span{color:#9fb0c4}
@media (max-width:560px){#h{max-width:calc(100% - 166px);left:8px;transform:none;text-align:left}#topr{gap:5px}#dm{padding:0 8px;font-size:9px}}
#ui:not(.open) [data-f],#ui:not(.open) #rm,#ui:not(.open) #hb,#ui:not(.open) #vl{display:none}
#ui{gap:8px}#ui button{border:1px solid #8899bb55;border-radius:8px;padding:10px 12px;box-shadow:0 3px 0 #0008,0 8px 18px #0006;transition:transform .12s,filter .12s}
#ui button:hover{filter:brightness(1.18)}#ui button:active{transform:translateY(2px);box-shadow:0 1px 0 #0008}
button:focus-visible{outline:2px solid #ffd23f;outline-offset:2px}#rmc{border-radius:12px;box-shadow:0 18px 50px #000a}
@media (prefers-reduced-motion:reduce){#ui button{transition:none}}
</style></head><body><canvas id="c"></canvas><div id="h">Arrastra y pellizca para explorar · Menú para ver más</div>
<div id="topr"><button id="dm" type="button" aria-label="Datos simulados: pasar a modo real" aria-pressed="false"><span class="dot" aria-hidden="true"></span><span id="dmt">SIMULADO</span></button><button id="dn" type="button" aria-label="Modo luna: pasar a día" aria-pressed="false"><span id="dni" aria-hidden="true">☾</span></button></div><div id="datawait" role="status" aria-live="polite"><b>MODO REAL</b><span>Sin datos de BRK. La escena no inventa transacciones ni bloques mientras espera.</span></div><div id="ui"><button id="mn" type="button" aria-expanded="false">☰ Menú</button><button data-f="all">🌌 Todo</button><button data-f="cal">🔥 Calderas</button><button data-f="red">🐟 Red</button><button data-f="blq">🔒 Bloque</button><button data-f="cad">⛓ Cadena</button><button data-f="ras">🧱 Rastro</button><button data-f="utxo">UTXO</button><button id="uxb" type="button">📚 UTXO explorer</button><button data-f="nod">📡 Nodos</button><button data-f="boy">🛟 Boyas</button><button id="hb" type="button">🪧 Cartel</button><button id="rm" aria-expanded="false">Léeme</button><button id="p">+</button><button id="m">−</button><button id="pz">⏸ Pausa</button><button id="st">⏭ Paso</button><button id="vl" aria-pressed="false" aria-label="Media velocidad">½×</button></div>
<div id="rmp" role="dialog" aria-modal="false" aria-labelledby="rmt"><div id="rmc"><div class="rmh"><h2 id="rmt">Léeme · qué es cada cosa en la escena</h2><button id="rmx" aria-label="Cerrar">Cerrar</button></div>
<p>Esta escena muestra qué hace un nodo de Bitcoin: recibe transacciones, las comprueba, forma un bloque y actualiza su estado. Es una maqueta: tamaños y tiempos están comprimidos y no valida firmas ni calcula hashes.</p>
<h3>La red</h3>
<p><b>Sin centro</b> — miles de nodos se conectan entre pares. Cada uno habla con unos pocos vecinos, comprueba por su cuenta lo que recibe y lo reenvía. Nadie da órdenes.</p>
<p><b>Cómo viaja una tx</b> — una cartera la firma y la entrega a un nodo. Este la valida, la guarda en su mempool (la sala de espera) y la anuncia a sus vecinos.</p>
<p><b>Cómo viaja un bloque</b> — un minero encuentra un hash válido y lo difunde. Cada nodo lo verifica, borra de su mempool las tx incluidas, actualiza las monedas sin gastar y lo reenvía.</p>
<p><b>Barcos a popa</b> — los tres barcos pequeños son otros nodos, unidos a la antena y entre sí. Se ven enteros en Menú → 📡 Nodos.</p>
<p><b>Señales</b> — puntos azules y verdes: tx que van y vienen. Cuadrado dorado: un bloque. Bandera gris: en espera; amarilla: validando; verde: aceptado. En REAL, el bloque entra primero desde los nodos. Los barcos y su ritmo son una representación, no tus peers.</p>
<h3>La animación: un ciclo de 24 segundos</h3>
<ol>
<li><b>Elegir y pesar</b> (0–9,6 s): el nodo consulta el set UTXO, suelta en el mar las tx que no valen y pesa las elegidas hasta llenar 6.000 vB (un bloque real admite cerca de 1.000.000 vB).</li>
<li><b>Reporte caja</b> (9,6–14,3 s): se anotan cabecera y coinbase, la tx que crea el subsidio (3,125 BTC) y recoge las comisiones.</li>
<li><b>Hash anterior</b> (14,3–15,2 s): la cadena se engancha al cofre; la cabecera apunta al bloque previo.</li>
<li><b>Minar</b> (15,2–19,2 s): los ASIC prueban nonces; cada hash por encima del target se rechaza.</li>
<li><b>Sello</b> (19,2–21,9 s): aparece un hash válido, baja la prensa y el pool ganador anota su recompensa.</li>
<li><b>Propagar</b> (21,9–24 s): el cofre cae al mar, la antena emite, los nodos aceptan y el set UTXO cambia.</li>
</ol>
<h3>Modo REAL</h3>
<p><b>Fuente</b> — en Menú toca SIMULADO/REAL y elige mempool.space, bitview.space o tu BRK local. mempool.space se consulta cada 20 s y además avisa por WebSocket; bitview, cada 10 s; BRK, cada 5 s.</p>
<p><b>Al llegar un bloque</b> — unos 7 s después de conectar se repasa el último, y luego cada bloque nuevo. El ciclo de 24 s se repite con una muestra de sus tx (unas 24). Ese bloque ya está minado: los nonces y el golpe de prensa son una reconstrucción.</p>
<p><b>Qué es real</b> — altura, pool, número de tx, comisiones totales, entradas y salidas del bloque, y la previsión de la mempool. El movimiento de peces, personas y barcos es ilustrativo.</p>
<p><b>Marcador</b> — indica si espera o repite un bloque, cuántas tx hay en la mempool y en el mar, y la conexión. «Mempool» suma las tx de los bloques previstos; «dibujadas» son solo las de las 10 columnas, todas reales; «listas» indica de cuántos bloques previstos se ha recibido la lista real, que puede no ser la última. La hora es la de la última consulta.</p>
<p><b>Loading…</b> — no se dibujan tx inventadas. Cada espacio de bloque sin lista muestra «Loading» en su centro y lo quita al dibujar sus tx. Si a los 45 s no ha llegado, pone «sin datos». mempool.space las envía por WebSocket; BRK y bitview, por consulta.</p>
<p><b>⟳ Recarga</b> — cada cuántos segundos (5, 10, 20 o 60) se repintan las columnas que han cambiado. No cambia la frecuencia de consulta de arriba.</p>
<p><b>▦ Próximo bloque</b> — mapa de las tx del siguiente bloque previsto.</p>
<h3>El mar y las boyas</h3>
<p><b>Criaturas</b> — cada una es una tx. Junto al barco, la especie indica el tamaño: pez (menos de 400 vB), delfín (menos de 1.000), tiburón (menos de 2.000) y ballena. En las columnas hay ocho, de plancton a kraken, según la guía en pantalla.</p>
<p><b>Color</b> — la comisión en sat/vB. Simulado: gris azulado menos de 6, azul 6–11, turquesa 12–19, amarillo verdoso 20–54, naranja 55–119, rojo 120 o más. REAL: 14 tramos, de violeta (menos de 0,15) a magenta (50 o más).</p>
<p><b>Red barredera</b> — sube a bordo las tx elegidas.</p>
<p><b>Boyas 1–10</b> — cierran cada uno de los próximos bloques previstos de 1 MvB. Primero entran las tx que más pagan por vB. El número de arriba es la comisión mediana. Es una previsión, no un orden garantizado.</p>
<h3>El barco, pieza a pieza</h3>
<p><b>Barco</b> — un nodo que además mina. En la red real, la mayoría de nodos no minan.</p>
<p><b>Antena</b> — mástil rojo y blanco con parabólica, paneles, radar y baliza: la conexión con los demás nodos.</p>
<p><b>Puente de mando</b> — BitcoinTalk, la prensa y los desarrolladores observan y opinan; las reglas las aplica cada nodo.</p>
<p><b>Reglas del nodo</b> — tablero que enciende prueba de trabajo, firmas y gastos, emisión y peso cuando hay bloque.</p>
<p><b>Foco de auditoría</b> — apunta a la prensa al salir un hash válido y a la cadena cuando tira de ella.</p>
<p><b>Cubierta</b> — usuarios envían tx en la lonja, comerciantes atienden la balanza e investigadores el cofre.</p>
<p><b>Balanza, grúa y cofre</b> — pesan la plantilla y la guardan: el cofre es el bloque.</p>
<p><b>Prensa y TARGET</b> — la pantalla compara el hash con el objetivo; la prensa marca que cumple. El sello es el propio hash.</p>
<p><b>Hashrate</b> — potencia estimada de toda la red; sin conexión muestra un ejemplo.</p>
<p><b>Calderas, motor y bus</b> — carbón, vapor y dinamo dan electricidad a la sala ASIC. Representan el gasto de energía de la minería.</p>
<p><b>Sala ASIC</b> — máquinas que prueban nonces sin parar. Solo un pool gana cada bloque.</p>
<p><b>Reparador</b> — de vez en cuando arregla las calderas. Es ambientación.</p>
<h3>Bajo cubierta: el set UTXO</h3>
<p><b>Biblioteca</b> — guarda las salidas sin gastar. Cada bloque retira libros gastados y añade nuevos; el marinero los busca. Toca un libro para enviarlo allí.</p>
<p><b>Tubería azul</b> — consulta si lo que una tx quiere gastar existe y sigue libre.</p>
<p><b>Libros con candado</b> — recompensas de coinbase: no pueden gastarse hasta pasar 100 bloques.</p>
<h3>La cadena y el fondo</h3>
<p><b>Cofre colgado</b> — el bloque más reciente, con una sola confirmación; aún podría sustituirse.</p>
<p><b>Rastro</b> — bloques anteriores. Cuantos más hay encima, más caro es revertirlos.</p>
<p><b>Cofres del pasado</b> — arrastra a la izquierda o busca por cofre, txid o wallet; toca un cofre para ver sus tx. Por defecto lee mempool.space, también en simulado. Menú → «Volver al barco» regresa.</p>
<h3>Controles</h3>
<p><b>Cámara</b> — arrastra, pellizca o usa + y −, que quedan fuera junto a Menú. Dentro están el buscador y las vistas Todo, Calderas, Red, Bloque, Cadena, Rastro, UTXO, Boyas y Nodos.</p>
<p><b>Tiempo</b> — Pausa, Paso (salta y explica el siguiente momento) y ½×, para el modo simulado. El sol/luna cambia la luz.</p>
<p><b>🪧 Carteles</b> — en el Menú. Empiezan ocultos: paso, marcador, leyendas, guía y rótulos generales.</p>
<p><b>📚 UTXO explorer</b> — reparte los bitcoins según su precio cuando se movieron por última vez (URPD). «EJEMPLO SIMULADO» significa cifras inventadas.</p>
</div></div>
<script>var LANG='es';try{LANG=localStorage.getItem('lang')||'es'}catch(e){}function LOC(){return LANG==='en'?'en-US':'es-ES'}</script>
<script>
const NAMES=["","","","Usuarios","Comerciantes","Investigadores"]; // los fogoneros (mineros) van sin rótulo
const cv=document.getElementById('c');let g=cv.getContext('2d'),W,H,D=1,t=0;
function rs(){D=devicePixelRatio||1;W=innerWidth;H=innerHeight;cv.width=W*D;cv.height=H*D}
addEventListener('resize',rs);rs();
const V=10,CYC=24,SEA=640,SINK=6.5,X0=135,BX=[370,490,610],FEE=['#3b8fb5','#f2b23a','#fff3a8'],COLS=['#6b4a2a','#3b4f6b','#5a3a3a','#c0562d','#3b6fd1','#3fa874'];
const fitZ=()=>Math.max(.17,Math.min(1.9,Math.min(W/1350,H/640)));
const ZN=()=>Math.max(1.1,fitZ()*1.05); // umbral de 'acercado', relativo al encuadre inicial
const cam={x:620,y:390,z:fitZ()};let tgt=null;
const R=(x,y,w,h,c)=>{g.fillStyle=c;g.fillRect(Math.floor(x),Math.floor(y),Math.ceil(w),Math.ceil(h))};
const hs=n=>{let s=Math.sin(n*127.1)*43758.5453;return s-Math.floor(s)};
const winOf=n=>Math.floor(hs((n+4.7)*11.37)*3);
const hx=s=>[1,3,5].map(i=>parseInt(s.substr(i,2),16));
const mix=(a,b,k)=>{a=hx(a);b=hx(b);return 'rgb('+a.map((v,i)=>Math.round(v+(b[i]-v)*k)).join()+')'};
const cl=(v,a,b)=>Math.max(a,Math.min(b,v)),wr=(v,p)=>((v%p)+p)%p,S=()=>t*V;
// ciclo: 1 elegir · 2 llenar cofre · 3 hash anterior · 4 minar · 5 nonce válido · 6 propagar (segundos)
const T_FILL=5.2,K_FILL=1.25,T_HASH=14.3,T_MINE=15.2,T_FOUND=19.2,T_OUT=20.5,T_DROP=21.9,T_BACK=22.2,T_NEW=23.4;
const CAP=6000; // vB por bloque en la maqueta (el real ronda 1.000.000 vB)
const qt=p=>(p-T_FILL)*K_FILL; // reloj de la lonja
const HEX='0123456789ABCDEF';
const blockHash=n=>RP?((n<cn&&RT.rb.previousblockhash)||RT.rb.id).replace(/^0+/,'0000').slice(0,6).toUpperCase():'0000'+HEX[wr(n*7,16)]+HEX[wr(n*13+5,16)];
const hexRnd=(seed,len)=>Array.from({length:len},(_,k)=>HEX[Math.floor(hs(seed*7+k)*16)]).join('');
const badHash=seed=>HEX[1+Math.floor(hs(seed*3+1)*15)]+hexRnd(seed+5,5); // nunca empieza por 0
// las boyas marcan los próximos bloques previstos
const surf=x=>{const a=dataMode==='sim'?t:Date.now()/1000;return 300+Math.sin(x*.04+a*1.6)*2+Math.sin(x*.013-a)*3};
const BN=10;
const BUX=[1310,1630,1950,2270,2590,2910,3230,3550,3870,4190];
const BANDX=[[1144,1240],[1320,1560],[1640,1880],[1960,2200],[2280,2520],[2600,2840],[2920,3160],[3240,3480],[3560,3800],[3880,4120]];
const NETX=1113,NETY=342;
const BANDS=[[6,'<6','#6173a6'],[12,'6-11','#3f9fd0'],[20,'12-19','#35c2a5'],[55,'20-54','#c3d65a'],[120,'55-119','#f0a53a'],[1e9,'120+','#ee5a46']];
const bcol=f=>BANDS.find(b=>f<b[0])[2];
const sizeS=vb=>vb<220?1:vb<300?2:3; // talla del pez
const QTX=[];let qsp=.6,capN=-9,flux=0,PROJ=[];
// El fondo marino queda reservado a medusas y polvo de plancton: los peces
// visibles son solo transacciones de la cola operativa.
// ---------- estado
const P=[],HD=[];let shk=0,MF=[],SEL=[],CH=[],cn=-1,cp=0,thrown=-1,rwn=-1,fsp=0,tug=-9,lp=0;
let day=0,dayTarget=0;
// 'sim' mantiene la maqueta local. 'real' no avanza la simulación: queda a la espera
// de un snapshot normalizado de BRK, para no inventar tx, bloques ni cifras.
let dataMode='sim',RP=0;
const em=(x,y,vx,vy,l,c,z,gr)=>P.push({x,y,vx,vy,l,m:l,c,z:z||2,g:gr||0});
for(let i=0;i<34;i++){const q=mkq(1140+Math.random()*460,334+Math.random()*158);q.ap=.5;QTX.push(q)}
{const q=mkq(1500,470,3200,4);q.ap=.5;QTX.push(q)} // una ballena barata: se ve cómo espera
for(let k=1;k<=16;k++)CH.push({born:-k*CYC,L:1,sp:1});CH.reverse();
const ST=[0,1,2].map(()=>({pu:0,fl:0}));
const PT=[[1104,326],[1094,246],[1030,232]],PL=[Math.hypot(10,80),Math.hypot(64,14)],PTL=PL[0]+PL[1];
const pp=s=>{if(s<PL[0]){const k=s/PL[0];return[PT[0][0]+(PT[1][0]-PT[0][0])*k,PT[0][1]+(PT[1][1]-PT[0][1])*k]}const k=Math.min(1,(s-PL[0])/PL[1]);return[PT[1][0]+(PT[2][0]-PT[1][0])*k,PT[1][1]+(PT[2][1]-PT[1][1])*k]};
const cxOf=c=>X0-V*(t-c.born),HANG=470,byOf=c=>{const nx=CH[CH.indexOf(c)+1];
 if(nx){const j=cl((t-nx.born)/SINK,0,1);return HANG+(SEA+2-HANG)*j*j*(3-2*j)}
 const k=cl((t-c.born)/SINK,0,1);return 262+(HANG-262)*Math.pow(k,1.4)+Math.sin(t*1.3)*4*k};
const ez=q=>q*q*(3-2*q);
function cartX(p){return p<T_OUT?705:p<T_DROP-.2?705-555*ez((p-T_OUT)/(T_DROP-.2-T_OUT)):p<T_BACK?150:p<T_NEW?150+555*ez((p-T_BACK)/(T_NEW-T_BACK)):705}
// ---------- cola de tx repartida entre las boyas (límites de bloque)
// tamaño (vB) y comisión (sat/vB) son independientes: hay ballenas baratas y peces caros
function mkq(x,y,vb,fee){
 const rnd=(a,b)=>a+Math.floor(Math.random()*(b-a));
 if(vb==null){const r=Math.random();vb=r<.56?rnd(140,380):r<.8?rnd(400,900):r<.94?rnd(1000,1800):rnd(2200,3600)}
 if(fee==null){const r=Math.random();fee=r<.34?rnd(2,14):r<.62?rnd(14,40):r<.86?rnd(40,120):rnd(120,400)}
 const X=x==null?1614+Math.random()*54:x,Y=y==null?334+Math.random()*158:y;
 return{fee,vb,s:sizeS(vb),x:X,y:Y,y0:Y,ap:0,ph:Math.random()*9,st:0,band:0,sl:0,nb:1,k:0,sx:0,sy:0,aboard:0};
}
// plantillas previstas: de más a menos sat/vB; lo que no cabe se salta y se prueba la siguiente
function project(){let left=QTX.filter(f=>f.st==0).sort((a,b)=>b.fee-a.fee);const out=[];
 while(left.length&&out.length<BN){const b=[],rest=[];let used=0;
  for(const f of left){if(used+f.vb<=CAP){b.push(f);used+=f.vb}else rest.push(f)}
  out.push(b);left=rest}
 return out}
// medOf: ver «mar profundo»
function txUpd(dt){
 qsp-=dt;
 if(qsp<=0){const vol=QTX.reduce((a,f)=>a+(f.st==0?f.vb:0),0);
  qsp=(vol<2.5*CAP?1.5:vol>4*CAP?4:2.4)+Math.random()*.8;QTX.push(mkq())}
 {const w=QTX.filter(f=>f.st==0); // mempool llena: se expulsa la de menor sat/vB
  if(w.length>80)QTX.splice(QTX.indexOf(w.reduce((a,f)=>f.fee<a.fee?f:a)),1)}
 PROJ=project();
 PROJ.forEach((b,bi)=>b.forEach((f,j)=>{f.band=bi;f.sl=j;f.nb=b.length}));
 for(let i=QTX.length-1;i>=0;i--){
  const f=QTX[i];f.ap=Math.min(1,f.ap+dt*1.6);
  if(f.st==2){QTX.splice(i,1);continue}
  if(f.st==1){
   if(f.wait>0){f.wait-=dt;continue}
   f.k+=dt/(f.dur||1.1);const k=cl(f.k,0,1),e=ez(k),tx=f.tx==null?NETX:f.tx,ty=f.ty==null?NETY:f.ty;
   f.x=f.sx+(tx-f.sx)*e;f.y=f.sy+(ty-f.sy)*e+Math.sin(t*8+f.ph)*2;
   if(k<.92&&Math.random()<dt*9)em(f.x+Math.random()*4-2,f.y+Math.random()*4-2,-5-Math.random()*8,(Math.random()-.5)*4,.45,'rgba(185,225,255,.38)',1);
   if(k>=1){f.st=2;MF.push({s:f.s,fee:f.fee,vb:f.vb,ph:f.ph,on:1,pr:0,src:f});
    for(let j=0;j<6;j++)em(tx+Math.random()*14-7,ty+Math.random()*16-8,(Math.random()-.5)*54,-16-Math.random()*28,.55,'#cfe8ff',2,120)}
   continue}
  const bx=BANDX[f.band];
  const tx0=bx[0]+(bx[1]-bx[0])*(f.nb>1?f.sl/(f.nb-1):.5);
  const ty0=cl(f.y0,326,548)+Math.sin(t*.75+f.ph)*5;
  const gl=Math.min(1,dt*1.7);
  f.x+=(tx0-f.x)*gl;f.y+=(ty0-f.y)*gl;
  if(Math.random()<dt*.3)em(f.x+f.s*3,f.y+3,-6-Math.random()*5,(Math.random()-.5)*4,.7,'rgba(150,210,255,.32)',1);
 }
}
function txCapture(){ // la plantilla: exactamente estas tx se pesan, entran en el cofre y se minan
 const b=project()[0]||[],N=b.length;
 const step=Math.min(.95,3.8/Math.max(1,N-1)),stepC=Math.min(.6,2.4/Math.max(1,N-1));
 SEL=b.map((f,i)=>{
  const d=Math.hypot(f.x-NETX,f.y-NETY);
  f.tx=NETX-10+((i*7)%21);f.ty=NETY-8+((i*11)%17);
  f.st=1;f.sx=f.x;f.sy=f.y;f.k=0;f.wait=.08*i;f.dur=.7+Math.min(1.6,d/430);f.aboard=0;
  for(let j=0;j<3;j++)em(f.x+Math.random()*6-3,f.y+Math.random()*6-3,(Math.random()-.5)*20,-12-Math.random()*18,.6,'rgba(200,235,255,.6)',1);
  return{f,t0:.3+i*step,tc:5.2+i*stepC,em:0}});
 if(N){flux=1;for(let j=0;j<10;j++)em(BUX[0]+(Math.random()-.5)*20,surf(BUX[0])+10,(Math.random()-.5)*40,-20-Math.random()*30,.9,'rgba(140,255,205,.55)',2,120)}
}
// ---------- actualización
function upd(dt){const n=Math.floor(t/CYC),p=t-n*CYC,q=qt(p);cp=p;
 if(n!=cn){cn=n;SEL=[]}
 if(p>=.15&&capN!=n){capN=n;txCapture()}
 if(p>=T_DROP&&thrown!=n){thrown=n;CH.push({born:t,L:0,sp:0,imp:0})}
 txUpd(dt);
 const nw=CH[CH.length-1];if(!nw.L&&t>=nw.born+SINK){nw.L=1;tug=t}
 while(CH.length&&cxOf(CH[0])<-3300){CH.shift();H0++} // si no, la altura de los cofres no avanza
 if(p>=T_FOUND+.25&&p<T_DROP&&(!VAULT[0]||VAULT[0].n!==cn)){VAULT.unshift({n:cn,at:t,fees:(SEL.reduce((a,x)=>a+x.f.vb*x.f.fee,0)/1e8).toFixed(4).replace('.',',')});VAULT.length=Math.min(VAULT.length,5)}
 if(lp<T_FOUND+.12&&p>=T_FOUND+.12){shk=.45;
  for(let i=0;i<24;i++)em(705+Math.random()*20-10,206,(Math.random()-.5)*160,-Math.random()*90,.6,'#ffe9a0',2,200);
  for(let i=0;i<16;i++)em(690+Math.random()*30,200,(Math.random()-.5)*140,-10-Math.random()*40,1.2,'rgba(235,245,255,.7)',4)}
 shk=Math.max(0,shk-dt);flux=Math.max(0,flux-dt*1.1);lp=p;
 if(p>=T_FOUND+1.5&&UT.n!==n&&SEL.length)utApply(n); // aterriza la copia: se aplica el diff
 for(let i=MF.length-1;i>=0;i--){const f=MF[i];f.pr+=70*dt;
  if(f.pr>=PTL){f.src.aboard=1;MF.splice(i,1);
   for(let j=0;j<3;j++)em(956+Math.random()*12,224,(Math.random()-.5)*26,-14-Math.random()*18,.7,'#cfe8ff',2,110)}}
 if(p>=T_FOUND&&p<T_FOUND+.8&&Math.random()<dt*22)P.push({x:503,y:184,vx:14+Math.random()*8,vy:-16-Math.random()*8,ax:0,g:0,l:1.1,m:1.1,s:2,c:'#e7edf5'});
 if(!nw.imp&&!nw.L&&byOf(nw)>=301){nw.imp=1;const sx=cxOf(nw);
  for(let i=0;i<26;i++)em(sx+Math.random()*30-15,300,(Math.random()-.5)*120,-60-Math.random()*90,1,'#cfe8ff',2,260);
  for(let i=0;i<8;i++)em(sx,300,(i-4)*14,0,1.2,'rgba(255,255,255,.7)',4)}
 if(!nw.L&&byOf(nw)>310&&Math.random()<dt*18)em(cxOf(nw)+Math.random()*24-12,surf(cxOf(nw)),(Math.random()-.5)*20,-8-Math.random()*10,.8,'rgba(200,235,255,.55)',2)
 if(!nw.L&&byOf(nw)>308&&Math.random()<dt*30)em(cxOf(nw)+Math.random()*30-15,byOf(nw)-26,0,-26,1.6,'rgba(190,225,255,.6)',2);
 if(!nw.L&&Math.random()<dt*25)em(168,226,-20-Math.random()*30,-Math.random()*40,.4,'#ffc060',2,120);
 if(t-tug<2.4)for(let j=0;j<10&&j<CH.length;j++){const c=CH[CH.length-1-j],tt=t-tug-j*.14;if(tt>0&&tt<.5&&Math.random()<dt*30)em(cxOf(c)+Math.random()*30-15,SEA,(Math.random()-.5)*20,-12-Math.random()*14,.9,'#7d8c99',3)}
 ambient(dt)}
function ambient(dt){
 ST.forEach((s,i)=>{if(s.ph==null)s.ph=i*.3125;if(actorState('s',i).anim==='work')s.ph+=dt*(.45+.25*cl(SEL.length/15,0,1)+.3*cl(flux,0,1));const u=s.ph%1;if(s.pu<.75&&u>=.75){s.fl=.3;const x=BX[i]-26;for(let k=0;k<3;k++)em(x,362,50+Math.random()*20,-30-Math.random()*20,.5,'#101015',3,160);for(let k=0;k<6;k++)em(x,362,Math.random()*70,-Math.random()*50,.7,'#ff9a30',2,120)}s.pu=u;s.fl=Math.max(0,s.fl-dt)});
 BX.forEach((bx,i)=>{const hot=ST[i].fl>0;
  if(Math.random()<dt*(hot?8:3.5))P.push({x:bx+Math.random()*6-3,y:144,vx:-2-Math.random()*4,vy:-23-Math.random()*7,ax:-4-Math.random()*3,g:0,l:4,m:4,s:3+Math.random()*2,c:hot?'#4d4854':'#77819a'});
  if(hot&&Math.random()<dt*6)em(bx+Math.random()*8-4,143,-10+Math.random()*16,-40-Math.random()*30,1,'#ffb347',1.5,70)});
 if(Math.random()<dt*20)em(92,322+Math.random()*10,-40-Math.random()*30,(Math.random()-.5)*10,1.2,'rgba(200,230,255,.7)',2);
 if(Math.random()<dt*7)em(BX[(Math.random()*3)|0]+30,250,Math.random()*12-6,-14,2.2,'rgba(230,240,255,.5)',3);
 if(Math.random()<dt*10)em(300+Math.random()*400,380,(Math.random()-.5)*8,-20-Math.random()*20,1.1,'#ff7a20',2);
 for(let i=P.length-1;i>=0;i--){const q=P[i];q.l-=dt;if(q.l<=0){P.splice(i,1);continue}q.vy+=q.g*dt;q.vx+=(q.ax||0)*dt;q.x+=q.vx*dt;q.y+=q.vy*dt}}
// ---------- sprites
function ffish(x,y,f,sc){
 const s=f.s||1,k=sc||1,ph=f.ph||0;
 const bw=Math.max(3,Math.round((5+2.4*s)*k)),bh=Math.max(2,Math.round((3+1.3*s)*k));
 const c=f.fee!=null?bcol(f.fee):FEE[s-1],x0=Math.round(x),y0=Math.round(y);
 const wg=Math.round(Math.sin(t*9+ph)*Math.max(1,k*.8));
 const tb=Math.max(1,Math.round(k)),tw=Math.max(2,Math.round(2.4*k));
 const glow=f.fee!=null&&f.fee>=55;
 R(x0,y0+bh,bw,1,'rgba(0,18,38,.35)');
 R(x0+bw,y0+Math.round(bh*.3)+wg,Math.max(1,Math.round(tw*.8)),Math.max(1,Math.round(bh*.4)),c);
 R(x0+bw+tb,y0-Math.round(k*.6)+wg,tw,Math.max(1,Math.round(bh*.55)),c);
 R(x0+bw+tb,y0+Math.round(bh*.55)+wg,tw,Math.max(1,Math.round(bh*.45)),c);
 R(x0,y0,bw,bh,c);
 R(x0+tw,y0-1,Math.max(1,bw-tw*2),1,c);
 R(x0+Math.round(bw*.4),y0-1-Math.max(1,Math.round(k*.8)),Math.max(2,Math.round(bw*.35)),Math.max(1,Math.round(k*.8)),c);
 R(x0+Math.round(bw*.52),y0-2-Math.max(1,Math.round(k*1.3)),Math.max(1,Math.round(bw*.2)),Math.max(1,Math.round(k*.7)),c);
 R(x0+1,y0,Math.max(1,bw-2),1,'rgba(255,255,255,.30)');
 R(x0+1,y0+bh-1,Math.max(1,bw-2),1,'rgba(0,10,25,.28)');
 R(x0+Math.round(bw*.45),y0+Math.round(bh*.55),Math.max(1,Math.round(bw*.3)),Math.max(1,Math.round(k*.9)),'rgba(0,0,0,.20)');
 R(x0+Math.round(bw*.3),y0+1,1,Math.max(1,bh-2),'rgba(0,0,0,.16)');
 R(x0+1,y0+1,Math.max(1,Math.round(k*.9)),Math.max(1,Math.round(k*.9)),'#0a1420');
 R(x0+1,y0+1,1,1,'#eaf6ff');
 R(x0,y0+Math.round(bh*.62),1,1,'rgba(0,0,0,.35)');
 if(glow){const gk=Math.sin(t*6+ph*3);if(gk>.55){R(x0+Math.round(bw*.65),y0-bh-2,1,2,'#fff8c8');R(x0+Math.round(bw*.65)+1,y0-bh-1,2,1,'#fff8c8')}if(gk<-.7){R(x0+Math.round(bw*.2),y0-2,1,1,'#fff8c8')}}
}
function creatureKind(vb){return vb<400?0:vb<1000?1:vb<2000?2:3}
const KR=[[140,380],[400,900],[1000,2000],[2200,3600]];
const PALS={},pal=c=>PALS[c]||(PALS[c]={m:c,h:mix(c,'#ffffff',.3),d:mix(c,'#000000',.3),dd:mix(c,'#000000',.5),b:mix(c,'#ffffff',.68)});
function drawCreature(x,y,f,sc,ship){
 const kind=creatureKind(f.vb),r=KR[kind];
 let k=(sc||1)*(kind?.88+.24*cl((f.vb-r[0])/(r[1]-r[0]),0,1):1);
 if(ship)k*=[1,.85,.75,.65][kind];
 [ffish,fdolphin,fshark,fwhale][kind](x,y,f,k);
}
function fdolphin(x,y,f,k){
 const ph=f.ph||0,x0=Math.round(x),y0=Math.round(y),wg=Math.round(Math.sin(t*9+ph)*Math.max(1,k)),c=pal(bcol(f.fee));
 const u=v=>Math.round(v*k),n=v=>Math.max(1,Math.round(v*k)),P=(a,b,w,h,c)=>R(x0+u(a),y0+u(b),n(w),n(h),c);
 P(3,6,10,1,'rgba(150,220,255,.14)');
 P(2,0,15,5,c.m);P(2,0,15,1,c.h);P(2,4,15,1,c.b);
 P(0,2,3,2,c.m);P(0,2,2,1,c.h);
 P(9,-2,3,2,c.d);P(10,-3,2,1,c.d);
 P(6,3,3,2,c.d);
 P(16,1+wg,2,3,c.d);
 P(17,-1+wg,3,2,c.m);P(17,3+wg,3,2,c.m);
 P(1,2,1,1,'#06202c');P(0,3,2,1,'rgba(0,0,0,.2)');
}
function fshark(x,y,f,k){
 const ph=f.ph||0,x0=Math.round(x),y0=Math.round(y),wg=Math.round(Math.sin(t*7+ph)*Math.max(1,k)),c=pal(bcol(f.fee));
 const u=v=>Math.round(v*k),n=v=>Math.max(1,Math.round(v*k)),P=(a,b,w,h,c)=>R(x0+u(a),y0+u(b),n(w),n(h),c);
 P(3,7,18,1,'rgba(150,220,255,.12)');
 P(2,1,20,6,c.m);P(2,1,20,1,c.h);P(3,6,18,1,c.b);
 P(-1,3,4,3,c.m);P(0,4,3,2,c.h);
 P(8,-5,2,6,c.d);P(10,-2,2,3,c.d);
 P(8,5,4,2,c.d);
 P(6,3,1,3,'rgba(0,0,0,.22)');P(8,3,1,3,'rgba(0,0,0,.22)');
 P(0,5,3,1,c.b);P(1,2,1,1,'#0a1420');
 P(21,0+wg,2,7,c.m);
 P(22,-3+wg,2,4,c.d);P(22,4+wg,2,4,c.d);
}
function fwhale(x,y,f,k){
 const ph=f.ph||0,x0=Math.round(x),y0=Math.round(y),wg=Math.round(Math.sin(t*5+ph)*Math.max(1,k)),c=pal(bcol(f.fee));
 const u=v=>Math.round(v*k),n=v=>Math.max(1,Math.round(v*k)),P=(a,b,w,h,c)=>R(x0+u(a),y0+u(b),n(w),n(h),c);
 P(4,12,20,1,'rgba(150,220,255,.12)');
 P(3,0,24,11,c.m);P(3,0,24,2,c.h);
 P(0,2,5,9,c.m);P(0,2,5,1,c.h);P(1,8,4,2,c.b);
 P(1,3,3,1,c.h);P(1,9,3,1,c.dd);
 P(6,9,18,1,c.b);P(8,10,14,1,c.h);
 P(9,8,7,3,c.d);P(11,10,4,1,c.d);
 P(21,-2,3,2,c.h);
 P(4,2,1,2,c.b);P(6,6,1,1,c.b);
 P(2,4,1,1,'#eaf7ff');P(2,5,1,1,'#0d2133');
 P(26,1+wg,2,7,c.m);
 P(27,-3+wg,4,4,c.d);P(27,7+wg,4,4,c.d);
}
function coin(x,y){R(x,y,4,4,'#d9a000');R(x+1,y,2,4,'#ffd23f');R(x,y+1,4,2,'#ffd23f');R(x+1,y+1,1,1,'#fff6b0')}
function panFish(x,y,f,kind){
 const col=f.fee!=null?bcol(f.fee):'#5aa9cf';
 const w=[5,6,7,8][kind],h=[3,3,4,4][kind];
 x=Math.round(x);const yb=Math.round(y),y0=yb-h;
 R(x,y0,w,h,col);R(x+1,y0-1,w-2,1,col);
 R(x+w,y0+1,1,Math.max(1,h-2),col);
 R(x+w+1,y0,1,1,col);R(x+w+1,y0+h-2,1,1,col);
 if(kind>=2)R(x+2,y0+1,2,1,'rgba(255,255,255,.22)');
 R(x+1,y0+1,1,1,'#0a1622');
 R(x,yb+1,w,1,'rgba(0,15,30,.35)')}
// sprites grandes: F admite medios píxeles y big() escala desde los pies
const SC=1.45,F=(x,y,w,h,c)=>{g.fillStyle=c;g.fillRect(x,y,w,h)},big=(x,y,z,fn)=>{g.save();g.translate(x,y);g.scale(z,z);g.translate(-x,-y);fn();g.restore()};
const disc=(x,y,r,c)=>{for(let d=-r;d<=r;d++){const w=Math.round(Math.sqrt(r*r-d*d));F(x-w,y+d,w*2+1,1,c)}};
// un solo uniforme para toda la tripulación; el pañuelo (col) identifica el puesto
function man(x,y,col,d,o){const b=o.b||0,up=o.up,w=o.w,k=Math.floor(t*10+o.i)%4,sw=w?[1.5,0,-1.5,0][k]:0,by=b/SC+Math.round(Math.sin(t*2.2+o.i*1.7))*.4,e=d>0?1:-1,blink=(t+o.i*1.3)%3.6<.14,skin='#f1c9a0',navy='#1f3566',white='#f4f7fb',hair='#6b4a2a';x=Math.round(x);
 g.save();g.translate(x,y);g.scale(SC,SC);F(-4.5,-.4,9,1.2,'rgba(0,0,0,.28)');
 for(const s of[-1,1]){const dx=s*sw*.6,lift=w&&k===(s<0?1:3)?1:0,lx=s<0?-3:.5;F(lx+dx*.5,-5.2+by*.3,2.5,4.2-lift,navy);F(lx-.3+dx,-1.4-lift,3.2,1.4,'#14161f')}
 F(-3.8,-11.4+by,7.6,6.4,white);F(e>0?-3.8:2.4,-11.4+by,1.4,6.4,'#c3ccdc');F(-3.8,-5.8+by,7.6,1,navy);
 F(-3.2,-11.6+by,6.4,1.6,navy);F(-3.2,-10.4+by,6.4,.4,white);F(-1.4,-10.2+by,2.8,1.3,col);F(-.6,-9+by,1.2,2.4,col);for(const q of[-8.8,-7.4])F(1.8,q+by,.5,.5,'#d9a441');F(-.7,-5.8+by,1.4,1,'#ffd23f');
 if(!o.na)for(const s of[-1,1]){const ax=s<0?-5.6:3.8,sg=w?s*sw*.5:0;
  if(up){F(ax,-15.4+by,1.8,5.6,white);F(ax,-15.4+by,1.8,1,navy);F(ax,-17+by,1.8,1.7,skin)}else{F(ax,-11+by+sg,1.8,5,white);F(ax,-7+by+sg,1.8,1,navy);F(ax,-6+by+sg,1.8,1.7,skin)}}
 F(-3.2,-16.8+by,6.4,5.4,skin);F(-3.2,-16.8+by,6.4,1.3,hair);F(e>0?-3.6:2.6,-16.4+by,1,3,hair);
 for(const q of e>0?[0,1.9]:[-2.7,-.8]){F(q,-14.8+by,.9,blink?.3:1.1,'#1a1a22');if(!blink)F(q+.5,-14.8+by,.4,.4,'#fff')}
 F(e>0?2.2:-3,-13.3+by,.8,.7,'#f09c8a');F(e>0?.4:-1.9,-12.5+by,1.5,up?.9:.4,'#8a3b2e');
 F(-3,-19.8+by,6,2.4,white);F(-3.8,-19+by,7.6,1.2,white);F(-3.5,-17.8+by,7,1.2,navy);F(-.6,-17.7+by,1.2,1,'#ffd23f');
 g.restore();if(NAMES[o.i])HD.push({nm:NAMES[o.i],x,y:y-20*SC+b,col})}
function shovel(x,y,u){big(x,y,SC,()=>shovelRaw(x,y,u))}
function shovelRaw(x,y,u){const H=[x+3,y-8],A=[x-10,y-3],B=[x-4,y-16],C=[x+12,y-11],L=(a,b,k)=>[a[0]+(b[0]-a[0])*k,a[1]+(b[1]-a[1])*k];
 const T=u<.25?A:u<.5?L(A,B,(u-.25)/.25):u<.75?L(B,C,(u-.5)/.25):u<.85?C:L(C,A,(u-.85)/.15);
 for(let k=0;k<=10;k++)R(H[0]+(T[0]-H[0])*k/10,H[1]+(T[1]-H[1])*k/10,1,1,'#7a5230');
 R(T[0]-1,T[1]-1,4,3,'#aab4c0');if(u>.25&&u<.8)R(T[0],T[1]-3,3,2,'#0b0b0f')}
function chest(cx,by,o){const x=Math.round(cx)-20,op=o.open||0,k=x+20,
  iron=(x,y,w,h)=>{F(x,y,w,h,'#2b303c');F(x,y,w*.3,h,'#596275')},wood=(x,y,w,h)=>{F(x,y,w,h,'#7a4c29');F(x,y,w,1,'#a87442');F(x,y+h-.8,w,.8,'#4a2c17')};
 if(op>.7){wood(x+2,by-39,36,11);F(x+4,by-37,32,8,'#3d2313');for(const d of[5,31])iron(x+d,by-39,4,11)}
 for(let r=0;r<4;r++)wood(x+1,by-20+r*5,38,5);F(x+1,by-20,4,20,'rgba(255,255,255,.1)');F(x+31,by-20,8,20,'rgba(0,0,0,.25)');
 for(const d of[5,31]){iron(x+d,by-20,4,20);for(const y of[-17,-10,-4])F(x+d+1.4,by+y,1.2,1.2,'#e7edf5')}
 F(x,by-2,40,2,'#2b303c');for(const d of[0,36])for(const y of[-20,-4]){F(x+d,by+y,4,4,'#d9a441');F(x+d,by+y,4,1,'#ffe9a0')}
 if(op>.3){F(x+3,by-23,34,4,'#1a0f08');for(let j=0;j<6;j++){const h=3+(j*7)%4;F(x+6+j*5,by-20-h,3.6,h,j%2?'#f3eedc':'#cfe0f0');F(x+6.6+j*5,by-19-h,2.4,.6,'#7a7a8a')}}
 if(op<=.3){for(let d=0;d<9;d++){const in_=d<4?(4-d)*1.6:0;F(x-1+in_,by-29+d,42-in_*2,1.05,d<2?'#b98250':d<6?'#8a5a30':'#6b4426')}
  F(x-1,by-24,42,.7,'#4a2c17');F(x-1,by-21,42,1.6,'#2b303c');for(const d of[5,31]){iron(x+d,by-28,4,8);F(x+d+1.4,by-26,1.2,1.2,'#e7edf5')}}
 else if(op<=.7)wood(x,by-34,40,7);
 if(o.lock||o.seal){F(k-5,by-15,3,11,'#8e241d');F(k+2,by-15,3,11,'#a82f26');disc(k,by-17,7,'#8e241d');disc(k,by-18,6,'#c0392b');disc(k,by-18,4,'#d9a441');disc(k,by-18,3,'#ffd86a');
  for(const[a,b]of[[-2,0],[-1,1],[0,0],[1,-1],[2,-2]])F(k+a,by-18+b,1.2,1.2,'#6b3a10');F(k-3,by-22,2,1,'#fff3c4')}
 if(o.glow)R(x-5,by-34,50,38,'rgba(255,220,100,'+o.glow*.2+')');
 if(o.heat)R(x,by-28,40,28,'rgba(255,120,40,'+o.heat*.16+')')}
// eslabones alternos (de cara y de canto), orientados según la curva; pu = posición del pulso de enlace
function chainL(x1,y1,x2,y2,L,fl,pu){const d=Math.hypot(x2-x1,y2-y1),sag=Math.sqrt(Math.max(0,L*L-d*d))*.5,P=[[x1,y1,0]];
 for(let i=1;i<=64;i++){const u=i/64,x=x1+(x2-x1)*u,y=Math.min(fl,y1+(y2-y1)*u+4*sag*u*(1-u)),a=P[i-1];P.push([x,y,a[2]+Math.hypot(x-a[0],y-a[1])])}
 const T=P[64][2],n=Math.max(1,Math.round(T/6));
 for(let k=0,j=1;k<=n;k++){const s=T*k/n;while(j<64&&P[j][2]<s)j++;const a=P[j-1],b=P[j],v=(s-a[2])/((b[2]-a[2])||1),lit=pu!=null&&Math.abs(k/n-pu)<.09;
  g.save();g.translate(a[0]+(b[0]-a[0])*v,a[1]+(b[1]-a[1])*v);g.rotate(Math.atan2(b[1]-a[1],b[0]-a[0]));
  if(k%2){F(-4,-1.2,8,2.4,lit?'#ffd23f':'#566073');F(-4,-1.2,8,.7,lit?'#fff6b0':'#98a3b5')}
  else{const c=lit?'#ffe27a':'#8d97a6';F(-4.5,-3.2,9,1.7,lit?'#fff6b0':'#c3ccda');F(-4.5,1.5,9,1.7,lit?'#d9a441':'#4a5363');F(-4.5,-1.5,2,3,c);F(2.5,-1.5,2,3,c)}
  g.restore()}}
// ---------- boyas: límites del bloque
const GL={'0':['###','#.#','#.#','#.#','###'],'1':['.#.','##.','.#.','.#.','###'],'2':['###','..#','###','#..','###'],'3':['###','..#','.##','..#','###'],'4':['#.#','#.#','###','..#','..#'],'5':['###','#..','###','..#','###'],'6':['###','#..','###','#.#','###'],'7':['###','..#','..#','..#','..#'],'8':['###','#.#','###','#.#','###'],'9':['###','#.#','###','..#','###']};
function digit(s,x,y,sc,col){for(let i=0;i<s.length;i++){const gm=GL[s[i]];if(!gm)continue;
 for(let r=0;r<5;r++)for(let c2=0;c2<3;c2++)if(gm[r][c2]=='#')R(x+i*4*sc+c2*sc,y+r*sc,sc,sc,col)}}
const HEXG={'0':['###','#.#','#.#','#.#','###'],'1':['.#.','##.','.#.','.#.','###'],'2':['###','..#','###','#..','###'],'3':['###','..#','.##','..#','###'],'4':['#.#','#.#','###','..#','..#'],'5':['###','#..','###','..#','###'],'6':['###','#..','###','#.#','###'],'7':['###','..#','..#','..#','..#'],'8':['###','#.#','###','#.#','###'],'9':['###','#.#','###','..#','###'],'A':['###','#.#','###','#.#','#.#'],'B':['##.','#.#','##.','#.#','##.'],'C':['###','#..','#..','#..','###'],'D':['##.','#.#','#.#','#.#','##.'],'E':['###','#..','##.','#..','###'],'F':['###','#..','##.','#..','#..'],'J':['..#','..#','..#','#.#','.#.'],'L':['#..','#..','#..','#..','###'],'N':['#.#','##.','#.#','#.#','#.#'],'O':['###','#.#','#.#','#.#','###'],'P':['##.','#.#','##.','#..','#..'],'R':['##.','#.#','##.','#.#','#.#'],'S':['###','#..','###','..#','###'],'T':['###','.#.','.#.','.#.','.#.'],'X':['#.#','#.#','.#.','#.#','#.#'],'U':['#.#','#.#','#.#','#.#','###']};
function hexText(s,x,y,sc,col){for(let i=0;i<s.length;i++){const gm=HEXG[s[i]];if(!gm)continue;
 for(let r=0;r<5;r++)for(let c2=0;c2<3;c2++)if(gm[r][c2]=='#')R(x+i*4*sc+c2*sc,y+r*sc,sc,sc,col)}}
function drawLimits(){ // cada boya marca dónde termina su bloque
 const a=cam.y-H/2/cam.z,b=cam.y+H/2/cam.z,c='rgba(130,255,200,'+(.3+.25*flux).toFixed(2)+')';
 for(let i=-1;i<BN;i++){const x=i<0?BUX[0]-160:BUX[i]+160;for(let y=i<0?SY:surf(x)+4;y<ABY;y+=14)if(y+8>a&&y<b)R(x-1,y,2,8,c)}}
function drawBuoys(){
 const BS=cl(.85/cam.z,1.3,4.5);
 for(let i=0;i<BN;i++){
  const x=BUX[i]+160,sy=surf(x),y=Math.round(sy+Math.sin(t*1.5+i*1.7)*.8);
  const pl=.5+.5*Math.sin(t*(2.4+i*.5)+i),on=pl>.5;
  const B=(dx,dy,w,h,c)=>R(x+dx*BS,y+dy*BS,Math.max(1,w*BS),Math.max(1,h*BS),c);
  B(-10,1.4,21,1.6,'rgba(8,45,75,.45)');                    // sombra en el agua
  B(-14,3.4,29,1.6,'rgba(130,255,200,.06)');
  B(-8,-4,17,3,'#dce8f6');B(-8,-4,17,1,'#ffffff');B(-8,-2,17,1,'#8fa3b8');   // casco
  B(-8,-16,17,12,'#1b2532');                                                  // borde del cuerpo
  B(-7,-15,15,10,'#eef6ff');B(-7,-15,15,1,'#ffffff');                          // cuerpo
  B(-7,-15,15,1.7,'#e8613a');B(-7,-6.8,15,1.7,'#e8613a');                      // franjas
  const ns=String(i+1),ng=1.3,ngap=1.3,nt=ns.length*3*ng+(ns.length-1)*ngap; // número
  for(let j=0;j<ns.length;j++){const ds=GL[ns[j]];if(!ds)continue;
   for(let r=0;r<5;r++)for(let c2=0;c2<3;c2++)if(ds[r][c2]=='#')B(-nt/2+j*(3*ng+ngap)+c2*ng,-12.4+r*ng,ng,ng,'#26303e')}
  B(-6,-18,13,2.4,'#2b3140');B(-6,-18,13,.9,'#5a6474');                        // castillo
  B(-2,-20.6,5,2.6,'#39414f');
  B(-1.4,-22.6,3.2,2.4,on?'#b6ffe0':'#5fbf9a');B(-1.2,-22.4,1,1,'#ffffff');    // faro
  B(5,-21,1,5,'#9fb0c4');                                                       // bandera
  B(6,-21,7,1,'#8dffd0');B(6,-20,7,2.6,'rgba(70,220,150,'+(.45+.3*pl).toFixed(3)+')');
  g.globalAlpha=.13+.05*pl;B(-1.2,-30,2.6,5,'rgba(160,255,215,1)');
  g.globalAlpha=.07+.03*pl;B(-1.8,-34.5,3.8,5,'rgba(160,255,215,1)');
  g.globalAlpha=.035+.015*pl;B(-2.6,-39,5.4,5,'rgba(160,255,215,1)');
  g.globalAlpha=1;
  const m=medOf(i)??(BL[i]?.[0]?+BL[i][0].fee.toFixed(1):null); // tasa media sobre la boya
  if(m!=null){const fs=cl(11/cam.z,10,40),l='~'+m.toLocaleString(LOC())+' sat/vB',ly=y-42*BS;
   g.font='700 '+fs+'px "Courier New",monospace';const w=g.measureText(l).width+fs*.8;
   R(x-w/2,ly-fs,w,fs*1.35,'rgba(6,18,31,.85)');R(x-w/2,ly+fs*.35,w,2,bcol(m));
   g.textAlign='center';g.fillStyle='#8dffd0';g.fillText(l,x,ly);g.textAlign='left'}
 }
}
// ---------- mar profundo: la cola son franjas ordenadas por tasa; nada se reordena, solo empuja
const TOPF=[420,48,30,21,15,11,8,6,4,2.5,1.2],FW=12,FH=8,NC=25,SY=352,ABY=2900,MVB=1e6;
let Q=[],BL=[],seen=-9,nextW=2.5,lastT=0,ghost=[],gT=-9,wn=0;
const ATL=[];
function fplank(x,y,f){const c=pal(bcol(f.fee));R(2,2,4,4,c.m);R(3,1,2,6,c.h);R(0,3,2,1,c.m);R(6,5,2,1,c.m);R(3,3,1,1,'#0a1420')}
function fmed(x,y,f){const c=pal(bcol(f.fee)),w=Math.sin(f.ph)>0?1:0;R(3,0,6,1,c.h);R(1,1,10,2,c.m);R(0,3,12,3,c.m);R(2,2,2,1,c.b);R(3,4,1,1,'#0a1420');R(8,4,1,1,'#0a1420');for(let k=0;k<4;k++){R(1+k*3+w,6,1,3,c.d);R(2+k*3-w,9,1,3,c.d)}}
function fturtle(x,y,f){const c=pal(bcol(f.fee)),w=Math.sin(f.ph)>0?1:-1;R(6,1,9,1,c.h);R(4,2,13,2,c.m);R(3,4,15,4,c.m);R(4,8,13,1,c.d);R(7,3,1,4,c.dd);R(11,3,1,4,c.dd);R(14,4,1,3,c.dd);R(0,4,4,4,c.b);R(1,5,1,1,'#0a1420');R(5,9+w,4,2,c.d);R(14,9-w,3,2,c.d);R(18,6,2,1,c.d)}
function fkraken(x,y,f){const c=pal(bcol(f.fee)),p=Math.sin(f.ph)>0?3:0;R(9,0,10,2,c.h);R(6,2,16,3,c.m);R(5,5,18,8,c.m);R(7,13,14,2,c.m);for(const e of[8,17]){R(e,8,3,3,'#fff');R(e+1,9,2,2,'#0a1420')}
 for(let j=0;j<6;j++)for(let k=0;k<6;k++)R(Math.round(6+j*3.2+(j-2.5)*k*.6+Math.sin(k*1.1+j+p)*1.2),15+k*2,2,2,k>3?c.d:c.m)}
const SP=[['Plancton','<150',150,[0,0,8,8],fplank,1],['Sardina','150–250',250,[0,-4,17,13],ffish,1.7],['Medusa','250–500',500,[0,0,12,12],fmed,.9],['Tortuga','0,5–1k',1000,[0,0,20,12],fturtle,1.6],['Delfín','1–2,5k',2500,[0,-3,20,10],fdolphin,2],['Tiburón','2,5–8k',8000,[-1,-5,25,14],fshark,1.9],['Ballena','8–25k',25000,[0,-4,31,17],fwhale,2],['Kraken','>25k',6e4,[0,0,28,28],fkraken,1.1]];
function atlas(){const g0=g,t0=t;t=0;
 SP.forEach((s,k)=>{for(let b=0;b<BANDS.length;b++){const pair=[0,1].map(n=>{const[bx,by,w,h]=s[3],e=document.createElement('canvas');e.width=w*3;e.height=h*3;
  g=e.getContext('2d');g.setTransform(3,0,0,3,-bx*3,-by*3);s[4](0,0,{s:2,fee:b?BANDS[b-1][0]:0,ph:n?1.047:-1.047},k==1?1.35:1);return e});
  let x0=1e9,y0=1e9,x1=0,y1=0;for(const e of pair){const d=e.getContext('2d').getImageData(0,0,e.width,e.height).data;
   for(let i=3;i<d.length;i+=4)if(d[i]>60){const x=(i>>2)%e.width,y=(i>>2)/e.width|0;x0=Math.min(x0,x);x1=Math.max(x1,x);y0=Math.min(y0,y);y1=Math.max(y1,y)}}
  pair.forEach((e,n)=>{const c=document.createElement('canvas');c.width=x1-x0+1;c.height=y1-y0+1;c.getContext('2d').drawImage(e,-x0,-y0);ATL[k*40+b*2+n]=c})}});
 g=g0;t=t0}
function mkT(k){const lo=k?SP[k-1][2]:110,vb=Math.round(lo+Math.random()*(SP[k][2]-lo)*(k>6?1:.9)),n=Math.max(1,Math.round(vb/170)),
 h=Math.max(1,Math.round(Math.sqrt(n*1.5/SP[k][5]))),w=Math.min(NC,Math.max(1,Math.round(n/h)));
 return{vb,kind:k,w,h,ph:Math.random()*9,x:0,y:0}}
// franja: un animal grande (opcional) y peces pequeños rellenando el hueco
function mkBand(fee,hero){
 const big=hero==null?null:mkT(hero),H=big?Math.max(2,big.h):2,occ=[],list=[];
 const put=(f,c,r)=>{for(let y=0;y<f.h;y++)for(let x=0;x<f.w;x++)occ[(r+y)*NC+c+x]=1;f.x=c*FW;f.y=r*FH;list.push(f)};
 const fits=(f,c,r)=>{if(c+f.w>NC||r+f.h>H)return false;for(let y=0;y<f.h;y++)for(let x=0;x<f.w;x++)if(occ[(r+y)*NC+c+x])return false;return true};
 if(big)put(big,Math.floor(Math.random()*(NC-big.w+1)),0);
 for(let i=0;i<NC*H;i++){if(occ[i])continue;const u=Math.random(),c=i%NC,r=i/NC|0;let f=mkT(u<.45?0:u<.85?1:u<.97?2:3);if(!fits(f,c,r))f=mkT(0);put(f,c,r)}
 return{fee,h:H*FH,list,vb:list.reduce((a,f)=>a+f.vb,0),band:BANDS.findIndex(b=>fee<b[0]),b:null,x:0,y:0,gx:0,gy:0,born:-9,hi:-9,img:null}}
const rHero=()=>{const u=Math.random();return u<.7?null:u<.84?4:u<.92?5:u<.965?6:u<.975?7:3};
function layout(travel){
 let b=0,used=0,yy=SY;BL=Array.from({length:BN},()=>[]);
 for(const s of Q){if(used+s.vb>MVB){b++;used=0;yy=SY}if(b>=BN){s.b=BN;continue}
  used+=s.vb;const gx=BUX[b]-150;
  if(s.b!=null&&s.b!==b&&!travel){s.x=gx;s.y=yy-16;s.born=t} // cambia de bloque: aparece, no cruza la pantalla
  s.b=b;s.gx=gx;s.gy=yy;yy+=s.h;BL[b].push(s)}
 Q=Q.filter(s=>s.b<BN)}
const insert=s=>{const i=Q.findIndex(q=>q.fee<s.fee);Q.splice(i<0?Q.length:i,0,s)};
function init(){atlas();
 for(let i=0;i<BN;i++){let v=0;while(v<(i==BN-1?.6:.98)*MVB){const s=mkBand(TOPF[i+1]+(TOPF[i]-TOPF[i+1])*Math.pow(Math.random(),2),rHero());v+=s.vb;Q.push(s)}}
 Q.sort((a,b)=>b.fee-a.fee);layout(true);Q.forEach(s=>{s.x=s.gx;s.y=s.gy})}
function wave(){ // una sola entrada cada pocos segundos, fácil de seguir
 const fee=Math.round(40+Math.random()*260),add=[mkBand(fee,[6,5,7,4][wn++%4])];let v=add[0].vb;
 while(v<55000){const s=mkBand(fee,null);v+=s.vb;add.push(s)}
 const i=Q.findIndex(q=>q.fee<fee);Q.splice(i<0?Q.length:i,0,...add);add.forEach(s=>{s.born=s.hi=t});add[0].tag=fee;layout(false);
 add.forEach(s=>{s.x=s.gx+140;s.y=s.gy})}
function dF(f,s,ox,oy){const a0=ATL[f.kind*40],ar=a0.width/a0.height,cw=f.w*FW,ch=f.h*FH;let w=Math.min(cw,ch*ar*1.2),h=Math.min(ch,cw/ar*1.2);
 if(f.w*f.h==1){const q=cl(Math.sqrt(f.vb/170),.65,1.05);w*=q;h*=q}
 const n=(f.kind>3?Math.floor((dataMode==='sim'?t:Date.now()/1000)*1.2+f.ph):Math.floor(f.ph))&1; // solo los grandes aletean
 g.drawImage(ATL[f.kind*40+(f.c??s.band)*2+n],ox+f.x+(cw-w)/2,oy+f.y+(ch-h)/2,w,h)}
function drawBand(s,x,y){
 if(s.block)return drawBlock(s,x,y);
 if(cam.z>.75){for(const f of s.list)dF(f,s,x,y);return}
 if(!s.img){const e=s.img=document.createElement('canvas'),g0=g;e.width=375;e.height=Math.ceil(s.h*1.25);g=e.getContext('2d');g.setTransform(1.25,0,0,1.25,0,0);
  for(const f of s.list)if(f.kind<4)dF(f,s,0,0);g=g0}
 g.drawImage(s.img,x,y,300,s.h);for(const f of s.list)if(f.kind>3)dF(f,s,x,y)}
function medOf(i){if(dataMode!=='sim')return RT.pb?.[i]?+RT.pb[i].medianFee.toFixed(1):null;const a=BL[i];if(!a||!a.length)return null;const v=a[a.length>>1].fee;return v<10?+v.toFixed(1):Math.round(v)}
function abyss(){
 const path=()=>{g.beginPath();g.moveTo(1130,320);g.lineTo(5600,320);g.lineTo(5600,ABY);g.lineTo(1120,ABY);g.lineTo(1040,SEA);g.lineTo(1130,SEA);g.closePath()};
 const gr=g.createLinearGradient(0,320,0,ABY);gr.addColorStop(0,'#0b355a');gr.addColorStop((SEA-320)/(ABY-320),'#06203b');gr.addColorStop(1,'#01040b');
 for(let k=0;k<8;k++){g.globalAlpha=(k+1)/9;R(1066+k*8,320,8,SEA-320,'#093050')}g.globalAlpha=1;
 g.fillStyle=gr;path();g.fill();
 if(day>0){g.fillStyle='rgba(38,125,170,'+(day*.22).toFixed(3)+')';path();g.fill()}
 R(1120,ABY,4480,120,'#1b252e');R(1120,ABY,4480,3,'#3a4c5a');for(let x=1180;x<5600;x+=150)rock(x+hs(x)*80,ABY+2,18+hs(x+1)*30,10+hs(x+2)*30)}
function drawSchools(){
 if(!ATL.length)init();
 const now=performance.now()/1000,live=dataMode!=='sim',dt=live?Math.min(.05,now-(RT.ft||now)):Math.max(0,t-lastT);RT.ft=now;lastT=t;
 if(live&&capN!==seen){seen=capN;ghost=BL[0];ghost.forEach(s=>{s.sx=s.x;s.sy=s.y});gT=t;Q=Q.filter(s=>!ghost.includes(s));BL[0]=[]}
 if(capN!==seen){seen=capN;ghost=BL[0];ghost.forEach(s=>{s.sx=s.x;s.sy=s.y});gT=t;const gone=new Set(ghost);Q=Q.filter(s=>!gone.has(s));layout(true);
  let v=Q.reduce((a,s)=>a+s.vb,0);while(v<9.5*MVB){const s=mkBand(1.2+Math.random()**2*13,rHero());s.born=t;v+=s.vb;insert(s)}layout(false);
  Q.forEach(s=>{if(s.born==t){s.x=s.gx;s.y=s.gy}});nextW=Math.max(nextW,t+3)}
 if(!live&&t>=nextW){nextW=t+4.8;wave()}
 const a=1-Math.exp(-dt*1.8);for(const s of Q){s.x+=(s.gx-s.x)*a;s.y+=(s.gy-s.y)*a;if(live)s.x+=Math.sin(now*1.6+s.gy*.05)*dt*14}
 const z=cam.z,vx0=cam.x-W/2/z,vx1=cam.x+W/2/z,vy0=cam.y-H/2/z,vy1=cam.y+H/2/z,vis=[];
 for(let i=0;i<BN;i++)if(BUX[i]-150<vx1&&BUX[i]+150>vx0)vis.push(i);
 g.imageSmoothingEnabled=z<1.5;
 vis.forEach(i=>{for(const s of BL[i]){if(s.y>vy1||s.y+s.h<vy0)continue;
   g.globalAlpha=cl((t-s.born)/1.4,0,1);drawBand(s,s.x+Math.sin(t*.5+s.y*.012)*1.6,s.y);g.globalAlpha=1}});
 const k=(t-gT)/2.4;
 if(k<1&&vx0<BUX[0]+150){const e=ez(cl(k,0,1));g.save();g.globalAlpha=1-e;g.translate(NETX,NETY);g.scale(1-e*.96,1-e*.96);g.translate(-NETX,-NETY);
  for(const s of ghost)if(s.sy<vy1+(vy1-vy0)*e)drawBand(s,s.sx,s.sy);g.restore()}
 g.imageSmoothingEnabled=true;
 vis.forEach(i=>{let bot=SY,v=0,n=0,q=1;g.font='700 13px "Courier New",monospace';
  for(const s of BL[i]){bot=Math.max(bot,s.gy+s.h);v+=s.vb;n+=s.list.length;
   const h=1-(t-s.hi)/3.5;if(h>0){R(s.x-4,s.y,3,s.h,'rgba(255,255,255,'+h.toFixed(2)+')');R(s.x+301,s.y,3,s.h,'rgba(255,255,255,'+h.toFixed(2)+')');
    if(s.tag){g.globalAlpha=h;R(s.x+70,s.y-17,160,16,'#06121f');g.fillStyle='#fff';g.textAlign='center';g.fillText('entra '+s.tag+' sat/vB',s.x+150,s.y-5);g.globalAlpha=1}}
   if(i==0&&!s.block&&v>=q*250000){R(1104,s.gy,20,1,'rgba(160,210,255,.6)');g.textAlign='right';g.fillStyle='rgba(190,225,255,.75)';g.fillText(q*250+' kvB',1100,s.gy+4);q++}}
  R(BUX[i]-150,bot+4,300,3,'rgba(130,255,200,.75)');
  const fs=cl(10/cam.z,16,56),m=medOf(i)??(BL[i][0]?+BL[i][0].fee.toFixed(1):null);
  g.textAlign='center';g.font='700 '+fs+'px "Courier New",monospace';
  [m==null?'':'~'+m.toLocaleString(LOC())+' sat/vB',n.toLocaleString(LOC())+' tx',(v/MVB).toLocaleString(LOC(),{maximumFractionDigits:2})+' MvB',BL[i][0]?.nN?'+'+BL[i][0].nN+' nuevas':'']
   .forEach((l,j)=>{g.fillStyle=j?'#cfe8ff':'#8dffd0';g.fillText(l,BUX[i],bot+8+fs*(j+1))});g.textAlign='left'})}
function seaKey(){ // guía de especies (vB)
 if(cam.x<1000||!ATL.length)return;const cw=Math.min(96,(W-16)/4),x0=W-8-cw*4;
 g.fillStyle='rgba(6,10,24,.82)';g.fillRect(x0,112,cw*4,48);g.textAlign='left';
 SP.forEach((s,i)=>{const x=x0+i%4*cw+3,y=115+(i>3?23:0),ar=ATL[i*40].width/ATL[i*40].height,w=Math.min(24,18*ar);g.drawImage(ATL[i*40+4],x,y+(18-w/ar)/2,w,w/ar);
  g.font='700 9px "Courier New",monospace';g.fillStyle='#fff';g.fillText(s[0],x+27,y+8);g.fillStyle='#9fc8e6';g.fillText(s[1],x+27,y+18)})}
function drawQTX(){
 for(const f of QTX){
  if(f.ap<=0||f.st==0&&dataMode==='sim')continue; // en espera: ya representadas en las columnas
  g.globalAlpha=cl(f.ap,0,1);
  drawCreature(f.x,f.y+(dataMode==='sim'?0:Math.sin(Date.now()/600+f.ph)*4),f,f.st==0?1.35:1.15,false);
  g.globalAlpha=1;
 }
}
// ---------- mundo
// ---------- capa de detalle: solo dibuja, no toca estado
function skyFill(y,h,cs){const q=g.createLinearGradient(0,y,0,y+h);cs.forEach((c,i)=>q.addColorStop(i/(cs.length-1),c));g.fillStyle=q;g.fillRect(-3400,y,9000,h)}
function detHorizon(){const n=1-day;
 skyFill(150,150,['rgba(90,130,210,0)',day>.5?'rgba(255,214,150,.4)':'rgba(84,120,200,.3)']);
 if(n>.01){g.globalAlpha=n;
  for(let i=0;i<220;i++){const x=-1500+hs(i+5)*3600,y=-390+hs(i+41)*560,a=.25+.3*Math.sin(t*1.7+i);F(x,y,1,1,'rgba(200,220,255,'+Math.max(.08,a)+')');if(i%17==0){F(x-2.5,y+.25,6,.5,'rgba(220,235,255,'+a+')');F(x+.25,y-2.5,.5,6,'rgba(220,235,255,'+a+')')}}
  for(const r of[58,44,33])disc(820,70,r,'rgba(170,195,255,.045)');g.globalAlpha=1}
 for(let k=0;k<14;k++){const x=-2600+k*520+hs(k+3)*200,w=130+hs(k)*180,h=16+hs(k+9)*26;
  blob([[x,302],[x+w*.18,302-h*.55],[x+w*.36,302-h],[x+w*.55,302-h*.5],[x+w*.74,302-h*.75],[x+w,302]],day>.5?'#3a6482':'#0b1a35');
  if(n>.3)for(let i=0;i<6;i++)if(hs(k*9+i)>.4)F(x+w*.2+i*w*.1,298-hs(i+k)*6,1.4,1.4,'rgba(255,214,130,.85)')}
 const x=1262;if(n>.1){const a=Math.sin(t*.7);blob([[x,250],[x+a*240,232],[x+a*240,274]],'rgba(255,235,170,'+(.09*n*Math.abs(a))+')')}
 blob([[x-9,302],[x-5,254],[x+5,254],[x+9,302]],'#d8d2c4');for(const y of[264,282])F(x-7,y,14,7,'#963038');
 F(x-7,252,14,2,'#2a323f');F(x-4,245,8,7,n>.3?'#ffe9a0':'#9fc8e6');blob([[x-7,245],[x,238],[x+7,245]],'#963038')}
function detSea(x0,x1){
 for(let i=0;i<14;i++){const x=-900+i*210+Math.sin(t*.35+i)*30;blob([[x,312],[x+22,312],[x-30,560],[x-105,560]],'rgba(150,215,255,'+(.022+.025*day)+')')}
 for(let x=Math.floor(x0/17)*17;x<x1;x+=17){const k=Math.sin(t*2+x);if(k>0){F(x,304+hs(x)*9,7*k,.8,'rgba(215,240,255,.45)');F(x+6,322+hs(x+1)*24,5*k,.7,'rgba(160,210,240,.22)')}}}
function detHull(){const fine=cam.z>.55;
 skyFill(318,90,['rgba(0,0,0,0)','rgba(0,0,0,.38)']);F(60,296,1070,1,'#fff8e4');F(60,300,1070,1,'#b9ad8c');
 if(!fine)return;
 for(let x=82;x<1112;x+=14){F(x,237,.7,9,'#4a2113');F(x+3,240,6,.5,'#96502f')}
 for(const y of[250,278,341,374,400])for(let x=80;x<1112;x+=9){F(x,y,1.6,1.6,'rgba(8,12,20,.6)');F(x,y,.8,.8,'rgba(210,222,240,.45)')}
 for(let i=0;i<46;i++){const x=90+hs(i+2)*1000,y=303+hs(i+8)*70;F(x,y,1.2,8+hs(i)*22,'rgba(150,80,40,.28)')}
 for(let x=96;x<1100;x+=7)F(x+Math.sin(t*3+x)*2,298+Math.sin(t*2+x*.3)*1.5,4,1.2,'rgba(230,245,255,.55)')}
function detDeck(){const n=1-day;
 for(const[x,top]of[[92,140],[1088,124]]){F(x,top,3,236-top,'#6f7a88');F(x,top,1,236-top,'#c3ccdc');disc(x+1.5,top,3,'#d9a441');
  for(let i=0;i<12;i++){const y=top+6+Math.sin(t*5-i*.6)*i*.25;F(x+3+i*3,y,3.3,19,i%4<2?'#f7931a':'#e68310')}
  txt('₿',x+21,top+20,'#fff',13)}
 g.lineWidth=.7;g.strokeStyle='rgba(190,205,230,.45)';g.beginPath();g.moveTo(1089,128);g.lineTo(1113,224);g.moveTo(93,144);g.lineTo(78,236);g.stroke();
 F(84,229,986,.8,'#3d4656');F(84,221.4,986,.7,'#aab4c0');
 for(let x=90;x<1065;x+=45)disc(x+1,222,2,'#d9a441');
 for(let x=112;x<1065;x+=135){F(x,224,5,6,'#2a323f');F(x+1,225,3,4,'#ffd479');if(n>.05){disc(x+2.5,227,11,'rgba(255,200,110,'+.09*n+')');disc(x+2.5,227,6,'rgba(255,215,140,'+.16*n+')')}}}
function bg(){
 skyFill(-400,700,['#02030a','#060c1d','#14305a']);
 if(day>0)R(-3400,-400,9000,700,'rgba(74,146,206,'+(day*.56).toFixed(3)+')');
 if(day<.99){g.globalAlpha=1-day;for(let i=0;i<110;i++)if(Math.sin(t*2+i)>-.7)R(-1500+hs(i)*3600,-390+hs(i+99)*340,2,2,'rgba(255,255,255,.75)');g.globalAlpha=1}
 const my=70;
 if(day<.99){g.globalAlpha=1-day;
  for(let dy=-26;dy<=26;dy+=2){const w=Math.floor(Math.sqrt(676-dy*dy));R(820-w,my+dy,2*w,2,'#dfe8ff')}
  R(808,my-8,6,4,'#b9c6e6');R(826,my+6,5,5,'#b9c6e6');R(812,my+12,4,3,'#c6d2ee');
  g.globalAlpha=1}
 if(day>.01){g.globalAlpha=day;
  for(let k=0;k<12;k++){const a=k*Math.PI/6;R(Math.round(820+Math.cos(a)*37),Math.round(my+Math.sin(a)*37),2,2,'rgba(255,225,120,.55)')}
  for(let dy=-26;dy<=26;dy+=2){const w=Math.floor(Math.sqrt(676-dy*dy));R(820-w,my+dy,2*w,2,'#ffd86a')}
  R(808,my-8,6,4,'#fff2b0');R(826,my+6,5,5,'#ffe28a');R(812,my+12,4,3,'#ffef9e');
  g.globalAlpha=1}
 for(let i=0;i<5;i++){const x=-1500+wr(hs(i)*3000+t*(4+i)-S()*.2,3200),y=-30+hs(i+7)*150;const c='rgba(38,62,108,.7)';R(x,y,100,8,c);R(x+14,y-7,60,7,c);R(x+28,y-12,30,5,c);R(x+10,y+8,76,3,'rgba(20,34,66,.6)');F(x+28,y-12,30,1,'rgba(180,210,255,.3)');F(x+14,y-7,14,1,'rgba(180,210,255,.22)')}
 detHorizon();
  skyFill(300,480,['#10405f','#06192e','#01050c']);
 if(day>0)R(-3400,300,9000,480,'rgba(38,125,170,'+(day*.30).toFixed(3)+')');
 if(day<.99){g.globalAlpha=1-day;for(let i=0;i<12;i++){const w=12-i;R(820-w+Math.sin(t*2+i)*3,304+i*8,2*w,2,'rgba(220,235,255,.16)')}g.globalAlpha=1}
 if(day>.01){g.globalAlpha=day;for(let i=0;i<12;i++){const w=12-i;R(820-w+Math.sin(t*2+i)*3,304+i*8,2*w,2,'rgba(255,210,90,.22)')}g.globalAlpha=1}
   seabed();}
// ---------- fondo marino y decoración
function blob(pts,c){g.fillStyle=c;g.beginPath();pts.forEach((q,i)=>i?g.lineTo(q[0],q[1]):g.moveTo(q[0],q[1]));g.closePath();g.fill()}
function stroke(x,y,cx,cy,x2,y2,w,c){g.strokeStyle=c;g.lineWidth=w;g.lineCap='round';g.beginPath();g.moveTo(x,y);g.quadraticCurveTo(cx,cy,x2,y2);g.stroke();g.lineCap='butt'}
// repite un motivo cada "paso" px, solo si está en pantalla
let OX=0;
function every(step,par,salt,fn){const a=cam.x+OX-W/2/cam.z-220,b=cam.x+OX+W/2/cam.z+220,o=S()*par;
 for(let n=Math.floor((a+o)/step);n*step-o<b;n++)fn(n*step-o-OX+hs(n*3+salt)*step*.6,k=>hs(n*7+salt+k*13))}
function rock(x,y,w,h){blob([[x-w,y+5],[x-w*.75,y-h*.6],[x-w*.2,y-h],[x+w*.45,y-h*.8],[x+w,y+5]],'#27343f');
 blob([[x-w*.75,y-h*.6],[x-w*.2,y-h],[x+w*.45,y-h*.8],[x,y-h*.55]],'#41545f');F(x-w*.3,y-h+1,w*.4,1.5,'#4f7a62')}
function seabed(){
 // cordilleras lejanas
 for(const[par,h0,c,st]of[[.25,70,'rgba(12,40,62,.8)',190],[.55,38,'rgba(20,50,66,.92)',130]])every(st,par,st,(x,r)=>{const h=h0*(.5+r(1));
  blob([[x-st,SEA+4],[x-st*.4,SEA-h*.55],[x-st*.1,SEA-h],[x+st*.2,SEA-h*.7],[x+st*.9,SEA+4]],c)});
 // pecio antiguo: cuadernas y mástil partido
 every(1700,.55,5,x=>{for(let k=0;k<7;k++)stroke(x+k*22,SEA,x+k*22-18,SEA-40,x+k*22+2,SEA-58+Math.abs(k-3)*8,4,'#172b34');
  stroke(x-20,SEA-6,x+60,SEA+2,x+160,SEA-14,6,'#1d343c');stroke(x+70,SEA,x+100,SEA-60,x+128,SEA-104,5,'#172b34');stroke(x+96,SEA-80,x+120,SEA-74,x+142,SEA-86,3,'#172b34')});
 // arena y estratos
 const gr=g.createLinearGradient(0,SEA,0,SEA+200);gr.addColorStop(0,'#77735c');gr.addColorStop(.18,'#4a4f49');gr.addColorStop(.55,'#27333a');gr.addColorStop(1,'#0d151d');
 g.fillStyle=gr;g.fillRect(-3400,SEA,9000,3200);F(-3400,SEA,9000,2,'#b3a67c');
 every(46,1,11,(x,r)=>{const y=SEA+9+r(1)*75;stroke(x,y,x+13,y-4,x+26,y,1.4,'rgba(200,185,135,'+(.35-(y-SEA)/300).toFixed(2)+')');F(x+30,y+5,3,2,'#8f8a72')});
 every(90,1,17,(x,r)=>{g.fillStyle='rgba(170,230,255,'+(.04+.04*Math.sin(t*1.7+r(2)*9)).toFixed(3)+')';g.beginPath();g.ellipse(x+Math.sin(t*.8+r(3)*6)*8,SEA+8,24+r(1)*20,4,0,0,7);g.fill()});
 // algas
 every(115,1,23,(x,r)=>{for(let k=0;k<3;k++){const h=28+r(k)*55,bx=x+k*7,sw=Math.sin(t*1.3+r(k+4)*7)*9,c=k%2?'#2f8f63':'#1f6e55';
  stroke(bx,SEA+3,bx-sw,SEA-h*.55,bx+sw,SEA-h,3,c);for(let m=1;m<4;m++){const u=m/4,lx=bx+sw*(3*u*u-2*u),d=m%2?1:-1;stroke(lx,SEA-h*u,lx+d*6,SEA-h*u-2,lx+d*10,SEA-h*u-8,2,c)}}});
 // corales, esponjas y rocas
 every(170,1,31,(x,r)=>{const kind=Math.floor(r(1)*4),c=['#c8626a','#d58a45','#8d6bb8','#c9a14a'][Math.floor(r(2)*4)];
  if(kind==0){for(let k=-2;k<=2;k++){const ex=x+k*9,ey=SEA-22-r(k+5)*18+Math.abs(k)*5;stroke(x,SEA+3,x+k*3,SEA-12,ex,ey,3.5,c);stroke((x+ex)/2,(SEA+ey)/2,ex+6,(SEA+ey)/2-4,ex+7,ey+4,2,c);disc(ex,ey,2,'#f0c9b0')}}
  else if(kind==1){for(let k=0;k<4;k++){const h=14+r(k+6)*24,px=x+k*8;F(px,SEA-h,6,h+3,c);F(px,SEA-h,2,h+3,'rgba(255,255,255,.22)');disc(px+3,SEA-h,3,'#2a1c24')}}
  else if(kind==2){for(let d=0;d<=16;d++){const w=Math.sqrt(289-(16-d)*(16-d));F(x-w,SEA-16+d,w*2,1.1,c)}for(let k=-2;k<=2;k++)stroke(x+k*6,SEA-2,x+k*9,SEA-9,x+k*4,SEA-14+Math.abs(k)*2,1.2,'rgba(60,20,30,.5)')}
  else{rock(x,SEA,22+r(3)*16,14+r(4)*16);rock(x+26,SEA+3,13,9)}});
 // estrellas, conchas, anémonas, cangrejos
 every(230,1,43,(x,r)=>{const y=SEA+14+r(1)*26;for(let k=0;k<5;k++){const a=k*1.2566+r(2)*6;stroke(x,y,x+Math.cos(a)*4,y+Math.sin(a)*2,x+Math.cos(a)*8,y+Math.sin(a)*5,2.6,'#e2804f')}
  for(let k=0;k<7;k++){const a=Math.PI*(1.1+k*.13);stroke(x+70,SEA+2,x+70+Math.cos(a)*7,SEA-8,x+70+Math.cos(a)*11+Math.sin(t*2+k)*2,SEA+Math.sin(a)*13,1.8,'#d977a8')}
  const cx=x+125+Math.sin(t*.7+r(3)*9)*18,cy=SEA+22;F(cx-6,cy-4,12,6,'#c4533f');F(cx-4,cy-7,1.5,3,'#eee');F(cx+3,cy-7,1.5,3,'#eee');for(const d of[-1,1]){disc(cx+d*9,cy-5,2,'#e06a50');for(let k=0;k<3;k++)stroke(cx+d*5,cy,cx+d*9,cy-1,cx+d*(8+k*2),cy+4+Math.sin(t*8+k)*(k%2),1.2,'#c4533f')}});
 // ánforas y ancla vieja
 every(760,1,53,x=>{for(const[dx,dy]of[[0,0],[22,8]]){disc(x+dx,SEA+dy-6,8,'#9a5f3c');F(x+dx-3,SEA+dy-19,6,7,'#9a5f3c');F(x+dx-5,SEA+dy-21,10,3,'#bd7d50');F(x+dx-5,SEA+dy-10,3,6,'#c58a5e')}
  const ax=x+360,c='#4c5a60';stroke(ax,SEA+10,ax+8,SEA-20,ax+18,SEA-46,5,c);stroke(ax-22,SEA-8,ax-8,SEA+22,ax+24,SEA+4,5,c);stroke(ax+5,SEA-34,ax+16,SEA-31,ax+28,SEA-28,4,c);disc(ax+20,SEA-50,6,c);disc(ax+20,SEA-50,3,'#0c2438')});
 // rayos de luz
 every(520,.3,61,(x,r)=>{blob([[x,300],[x+18+r(1)*20,300],[x+170+r(2)*40,SEA],[x+100,SEA]],'rgba(130,200,245,'+(.035+.015*Math.sin(t*.6+r(3)*8)).toFixed(3)+')')});
 // medusas
 every(640,.5,71,(x,r)=>{const c=['190,140,255','135,225,255','255,150,210'][Math.floor(r(1)*3)],pu=Math.sin(t*2+r(2)*9),y=410+r(3)*150+Math.sin(t*.9+r(4)*7)*14,w=11+pu*1.5;
  disc(x,y,18,'rgba('+c+',.05)');g.fillStyle='rgba('+c+',.5)';g.beginPath();g.ellipse(x,y,w,10-pu,0,Math.PI,2*Math.PI);g.fill();F(x-w,y-1,w*2,2,'rgba('+c+',.8)');
  for(let k=-2;k<=2;k++)stroke(x+k*4,y+1,x+k*4+Math.sin(t*3+k)*5,y+12,x+k*5,y+24+pu*3,1,'rgba('+c+',.4)')});
 // bancos de peces
 every(430,1.8,83,(x,r)=>{const y=390+r(1)*170,c=['#3f7f9c','#8a7f4a','#5a6f9c'][Math.floor(r(2)*3)];for(let k=0;k<7;k++){const fx=x+(k%3)*17+k*3,fy=y+(k%4)*9+Math.sin(t*3+k)*2,w=Math.sin(t*9+k)*1.5;
  g.fillStyle=c;g.beginPath();g.ellipse(fx,fy,6,2.6,0,0,7);g.fill();blob([[fx+4,fy],[fx+10,fy-3+w],[fx+10,fy+3+w]],c);F(fx-4,fy-1,1.2,1.2,'#eaf6ff')}})}
// vigías = nodos completos y usuarios que auditan; no son pools (van fuera de NAMES)
// ---------- contrato de actores: se calcula una vez por frame. s=marinero, w=vigía, l=bibliotecario
const IDLE={anim:'idle',dir:0,flash:false};let ACT={},libX=902,HL=null;
function actorState(kind,i){return ACT[kind+i]||IDLE}
function actorFrame(){ACT={};if(dataMode!=='sim'&&!RP){for(let i=0;i<3;i++)ACT['s'+i]={anim:'work',dir:1};return} // REAL en espera: los fogoneros siguen
 const p=cp,q=qt(p),age=UT.n>=0?t-UT.at:99,winB=winOf(cn),link=t-tug,press=p>=T_FOUND&&p<T_DROP,read=checking()>=0||badTx()>=0,
  used=SEL.reduce((a,x)=>a+(q>=x.t0+.8?x.f.vb:0),0),pick=SEL.some(x=>q>=x.t0-.15&&q<x.t0+.25),full=used>=CAP*.85&&q<8.2,
  set=(k,anim,dir,flash)=>ACT[k]={anim,dir,flash:!!flash};
 for(let i=0;i<3;i++)press&&i===winB?set('s'+i,'win',1,Math.sin(t*10)>0):set('s'+i,SEL.length||flux>0?'work':'idle',1);
 set('s3',pick||full?'work':'idle',used>0&&q<8.2&&!pick?-1:1);
 if(q>=8.2&&q<9.9)set('s4','pull',-1);else if(q>=10.35&&q<10.95)set('s4','work',1,1);
 if(link>=0&&link<1)set('s5','pull',-1);else if(p>=T_OUT&&p<T_DROP)set('s5','brace',-1);
 if(link>=0&&link<1.2)set('w0','work',-1,Math.sin(t*14)>0);
 if(press)set('w1','work',1,1);
 if(age<.5)set('w2','win',1,1);else if(read)set('w2','work',1,Math.sin(t*9)>0);
 if(age<.65)set('l0','pull_book',-1);else if(age>=.85&&age<1.5)set('l0','put_book',-1);else if(read)set('l0','idle',1,1)}
const MARI={u:.3,d:.15,h:0,ph:'walk',at:0,last:0,s:null,kind:'look',req:null,n:0,seen:-9,wx:846,wy:380};
function lbPick(){const L=UT.slots.filter(v=>v.st==='present');return L[Math.floor(hs(++MARI.n*7.3)*L.length)]}
function librarian(){const dt=cl(t-MARI.last,0,.05),sim=dataMode==='sim'||RP;MARI.last=t;
 if(sim&&UT.at!==MARI.seen){MARI.seen=UT.at;const L=UT.slots.filter(v=>v.st==='new');if(L.length)MARI.req=[L[Math.floor(L.length/2)],'new']}
 const lk=lkBook();if(lk){const key=cn+(lk.k<0?'b':'');MARI.hit={...lk,at:t};if(MARI.key!==key){MARI.key=key;MARI.req=[lk.v,'check']}}
 if(!MARI.s||!UT.slots.includes(MARI.s)){MARI.s=lbPick();MARI.ph='walk';MARI.h=0;if(!MARI.s)return}
 const go=()=>{[MARI.s,MARI.kind]=MARI.req||[lbPick(),'look'];MARI.req=null;MARI.ph='walk'};
 if(MARI.req&&MARI.ph==='walk')go();else if(MARI.req&&(MARI.ph==='read'||MARI.ph==='climb'))MARI.ph='down';
 const sp=MARI.kind==='check'||MARI.req?.[1]==='check'?3:1,lec=MARI.kind==='check';
 const S=MARI.s,sd=S.sd,feet=Math.min(340,S.base+62),need=lec?0:(340-feet)/280;
 let walk=false;
 if(MARI.ph==='walk'){const du=(lec?0:sd*.72)-MARI.u,dd=(lec?.155:S.d+S.dw/2)-MARI.d;
  MARI.u+=Math.sign(du)*Math.min(Math.abs(du),dt*1.1*sp);MARI.d+=Math.sign(dd)*Math.min(Math.abs(dd),dt*.45*sp);
  walk=Math.abs(du)+Math.abs(dd)>.01;if(!walk){MARI.ph=lec?'read':'climb';MARI.at=t}}
 else if(MARI.ph==='climb'){MARI.h=Math.min(1,MARI.h+dt*sp/(.3+need));if(MARI.h>=1){MARI.ph='read';MARI.at=t}}
 else if(MARI.ph==='read'){if((t-MARI.at>2.6&&!(MARI.kind==='check'&&lk))||t<MARI.at)MARI.ph='down'}
 else{MARI.h=Math.max(0,MARI.h-dt*sp/(.3+need));if(!MARI.h)go()}
 const k=1/(1+MARI.d*1.4),f=need*MARI.h,u=MARI.u+sd*.24*f,fy=340-280*f,
  wx=UX+(CX+u*HW*k)*UK,wy=UY+(133+(fy-133)*k)*UK,z=1.5*k;
 MARI.wx=libX=wx;MARI.wy=wy;
 const W3=(u,y)=>[UX+(CX+u*HW*k)*UK,UY+(133+(y-133)*k)*UK],line=(a,b,c,w)=>{g.strokeStyle=c;g.lineWidth=w;g.beginPath();g.moveTo(...a);g.lineTo(...b);g.stroke()};
 if(need>0&&MARI.ph!=='walk'){for(const o of[-.04,.04])line(W3(sd*.7+o,344),W3(sd*.98+o,60),'#c8915a',1.6*k);
  for(let y=325;y>70;y-=22){const q=sd*(.7+.28*(344-y)/284);line(W3(q-.04,y),W3(q+.04,y),'#8a5a30',1.1*k)}}
 ell(wx,wy,9*z,2.4*z,'rgba(0,0,0,.35)');
 const read=MARI.ph==='read',dir=read||MARI.ph==='climb'?sd:((lec?0:sd*.72)-MARI.u>0?1:-1);
 ell(wx,wy-10*z,22*z,19*z,'rgba(255,200,110,.13)');
 g.save();g.translate(wx,wy);g.scale(z,z);man(0,0,'#2fbfa7',dir,{i:9,w:walk||MARI.ph==='climb'||MARI.ph==='down',up:read&&t-MARI.at<.7||MARI.ph==='climb'});g.restore();
 if(!read){const x=wx-dir*7.5*z;F(x-2*z,wy-9*z,4*z,z,'#46506a');F(x-1.5*z,wy-8*z,3*z,4*z,'#ffd479');F(x-2*z,wy-4*z,4*z,z,'#46506a')}
 const hx=wx+dir*9*z,hy=wy-15*z;
 if(MARI.kind==='new'&&walk){R(hx-2,hy-4,4*z,7*z,'#6dffa0')}
 if(!read)return;
 const q=cl((t-MARI.at)/.5,0,1),bx=S.x+S.w/2,by=S.y-S.hh/2,open=t-MARI.at>.9;
 g.strokeStyle=MARI.kind==='new'?'#6dffa0':'#ffe08a';g.lineWidth=.8;if(!lec)g.strokeRect(S.x-.6,S.y-S.hh-.6,S.w+1.2,S.hh+1.2);
 if(S.st==='present'&&MARI.kind!=='new'&&!lec){F(S.x,S.y-S.hh,S.w,S.hh,'#140b06');
  const x=bx+(hx-bx)*q,y=by+(hy-by)*q;
  if(open){F(x-6*z,y-3*z,6*z,7*z,'#f3eedc');F(x,y-3*z,6*z,7*z,'#e0d9c4');for(let j=0;j<3;j++){F(x-5*z,y+(j*1.8-1.5)*z,4*z,.5*z,'#6f6654');F(x+z,y+(j*1.8-1.5)*z,4*z,.5*z,'#6f6654')}F(x-6*z,y+4*z,12*z,z,S.col)}
  else F(x-1.5*z,y-4*z,3*z,8*z,S.col)}
 if(sim){const m=['GRANDE','MEDIA','DUST'][S.m],h=MARI.kind==='check'&&MARI.hit,msg=h?(h.k<0?(h.gone?'YA GASTADA ✗':'FIRMA NO VÁLIDA ✗'):dataMode==='sim'?'TX '+(h.k+1)+'/'+SEL.length+' · EXISTE ✓':'ENTRADAS EN EL SET ✓'):MARI.kind==='new'?'+ NUEVA SALIDA':S.st==='present'?m+' · SIN GASTAR ✓':S.st==='new'?m+' · RECIÉN CREADA':'HUECO · YA GASTADA',
   w=msg.length*2.7+6,x=cl(wx,740+w/2,932-w/2),y=Math.max(272,wy-36*z-4);
  R(x-w/2,y-6,w,9,'#b8862e');R(x-w/2+1,y-5,w-2,7,'#101624');txt(msg,x,y+.5,h&&h.k<0?'#ff8a7a':'#ffe9a0',4.4)}}
const VG=[{nm:'BitcoinTalk',x:275,y:136,d:-1,dy:0,ly:-12},{nm:'Prensa',x:320,y:136,d:1,dy:0,ly:0},{nm:'Desarrolladores',x:346,y:196,d:1,dy:2,ly:0}];
function bridge(p){const sim=(dataMode==='sim'||RP),link=sim&&t-tug>=0&&t-tug<.7,val=sim&&p>=T_FOUND&&p<T_FOUND+.7;
 // caseta inferior y timonera con cristalera inclinada a proa
 F(240,170,95,66,'#d5dde8');F(240,170,10,66,'#aeb9c9');F(325,170,10,66,'#eef3f9');F(240,170,95,3,'#8795aa');F(240,230,95,6,'#a8362c');
 for(let x=244;x<334;x+=9){F(x,175,1,1,'#7c899e');F(x,227,1,1,'#7c899e')}
 disc(312,194,7,'#ff7a45');for(const[x,y]of[[310.5,187],[310.5,198],[305,192.5],[316,192.5]])F(x,y,3,3,'#fff');disc(312,194,3,'#d5dde8');
 const poly=(q,c)=>{g.fillStyle=c;g.beginPath();q.forEach((v,i)=>i?g.lineTo(v[0],v[1]):g.moveTo(v[0],v[1]));g.fill()};
 poly([[240,141],[344,141],[336,170],[240,170]],'#eef3f9');poly([[244,144],[340,144],[335,163],[244,163]],'#10324a');F(244,155,92,8,'rgba(255,190,90,.3)');
 disc(288,149,3.2,'#14161f');F(284,144.5,8,2.5,'#f2f2f2');
 disc(254,155,6,'#06251a');for(let v=0;v<6;v+=.7)F(254+Math.cos(t*2.4)*v,155+Math.sin(t*2.4)*v,.9,.9,'#6dffb0');F(257,152,1,1,'#baffd8');
 for(const x of[315]){F(x+1,149,13,10,'#06121c');for(let k=0;k<4;k++)F(x+2,150.5+k*2.2,4+hs(x+k+Math.floor(sim?t*2:0))*7,.9,k===0?'#ffd479':'#6dffb0');F(x+6,159,3,3,'#46506a')}
 {const a=Math.sin(t*.7)*.8;disc(288,160,6,'#8a5a30');disc(288,160,4.5,'#0d2233');for(let k=0;k<6;k++){const q=a+k*1.047;for(let v=0;v<7.5;v+=.8)F(288+Math.cos(q)*v,160+Math.sin(q)*v,.8,.8,'#c8915a')}disc(288,160,1.5,'#ffd23f')}
 F(303,156,1,8,'#8d97a6');F(299,153,9,3,'#3f8b62');F(300,156,7,4,'rgba(255,240,180,.3)');
 for(const x of[263,278,297,311]){F(x,144,2,19,'#eef3f9')}
 for(const x of[246,266,281,299,314]){F(x,146,8,.8,'rgba(255,255,255,.4)');F(x,148,4,.8,'rgba(255,255,255,.25)')}
 F(240,163,96,2.5,'#b8862e');
 // techo y barandilla
 F(234,134,114,7,'#2b3950');F(234,134,114,1.5,'#e7edf5');F(234,139.5,114,1.5,'#d9a441');
 for(let x=236;x<=340;x+=13)F(x,126,1,8,'#d9e2ec');F(236,126,105,1,'#fff');F(236,130,105,.6,'#aab4c0');
 F(235,136,3,3,'#ff5a4e');F(344,136,3,3,'#3dff8a');
 // tablero de reglas: cada nodo las comprueba por sí mismo
 F(245,180,56,44,'#b8862e');F(246.5,181.5,53,41,'#07182e');txt('REGLAS DEL NODO',273,189,'#ffd479',4.8);
 ['PRUEBA DE TRABAJO','FIRMAS Y GASTOS','EMISIÓN Y PESO'].forEach((n,k)=>{const ok=sim&&p>=T_FOUND+.35*k&&p<T_DROP+1.5;F(249,194+k*9,3.5,3.5,ok?'#3dff8a':'#26404a');txt(n,276,198+k*9,ok?'#eafff2':'#6f86a0',4.3)});
 R(305,206,15,30,'#1a1f29');F(306,207,13,29,'#46506a');disc(312,214,3,'#8d97a6');disc(312,214,2,'#ffd479');F(316,222,2,3,'#ffd23f');
 // antena: mástil rojo y blanco con tirantes, paneles, parabólica, radar y baliza
 {const L=(a,b,c,d,w,col)=>stroke(a,b,(a+c)/2,(b+d)/2,c,d,w,col),hw=y=>2.2+(y-62)/9;
 for(const e of[-1,1])L(297+e*3.5,74,297+e*34,134,.6,'rgba(201,211,224,.6)');
 F(283,132,28,3,'#515a6b');F(285,131,24,1.4,'#c9d3e0');
 for(let k=0;k<6;k++){const y=134-12*k,z=y-12,a=hw(y),c=hw(z),col=k%2?'#e7edf5':'#d9483b';
  L(297-a,y,297+c,z,.7,col);L(297+a,y,297-c,z,.7,col);L(297-c,z,297+c,z,1,col);for(const e of[-1,1])L(297+e*a,y,297+e*c,z,2,col)}
 L(297,62,297,45,1.5,'#e7edf5');F(283,69,28,1.5,'#aab4c0');
 for(const x of[280,310]){F(x,62,4,15,'#f3f6fa');F(x+2.8,62,1.2,15,'#8d97a6')}
 L(282,96,297-hw(96),100,1.6,'#8d97a6');g.save();g.translate(281,95);g.rotate(.35);
 for(const[rx,ry,c]of[[6,13,'#e7edf5'],[4,10.5,'#9aa7bb']]){g.fillStyle=c;g.beginPath();g.ellipse(0,0,rx,ry,0,0,7);g.fill()}
 L(0,-11,-11,0,.8,'#c9d3e0');L(0,11,-11,0,.8,'#c9d3e0');disc(-11,0,1.8,'#ffd479');g.restore();
 F(301,113,15,1.6,'#8d97a6');F(314,107,2,7,'#8d97a6');{const w=Math.abs(Math.cos(t*2))*10+1;F(315-w,104,w*2,3,'#e7edf5');F(315-w,106,w*2,1,'#8d97a6')}
 const on=Math.sin(t*3)>0;if(on)disc(297,43,8,'rgba(255,90,78,.25)');disc(297,43,2.6,on?'#ff5a4e':'#7a2a2a');
 const arcs=(n,v,r,w,rgb)=>{g.lineWidth=w;for(let k=0;k<n;k++){const u=(v+k/n)%1;g.strokeStyle='rgba('+rgb+','+(.85*(1-u)).toFixed(2)+')';for(const a of[Math.PI,0]){g.beginPath();g.arc(297,43,5+u*r,a-.65,a+.65);g.stroke()}}};
 if(sim||RT.b)arcs(3,t*.6,18,1.2,'111,211,255');
 if(sim&&p>=T_DROP&&p<T_DROP+1.5)arcs(3,(p-T_DROP)*.9,62,2.4,'255,210,63')}
 // foco de auditoría orientable
 const an=link?2.32:val?-.07:.1+.3*Math.sin(t*.6),al=link||val?.3:.05,c=Math.cos(an),n=Math.sin(an),L=link?175:720,ox=257+c*8,oy=125+n*8;
 for(const[w,m]of[[34,.55],[13,1]]){const gr=g.createLinearGradient(ox,oy,ox+c*L,oy+n*L);gr.addColorStop(0,'rgba(255,248,200,'+al*m+')');gr.addColorStop(1,'rgba(255,248,200,0)');g.fillStyle=gr;
  g.beginPath();g.moveTo(ox+n*3,oy-c*3);g.lineTo(ox+c*L+n*w,oy+n*L-c*w);g.lineTo(ox+c*L-n*w,oy+n*L+c*w);g.lineTo(ox-n*3,oy+c*3);g.fill()}
 for(let k=0;k<16;k++){const u=(k/16+t*.04)%1,d=(hs(k+3)-.5)*(5+44*u);F(ox+c*L*u-n*d,oy+n*L*u+c*d,1.4,1.4,'rgba(255,250,220,'+(al*4*(1-u)).toFixed(3)+')')}
 g.save();g.translate(257,125);g.rotate(an);
 F(-10,-3.5,3,7,'#2b3140');F(-8,-6,15,12,'#8d97a6');F(-8,-6,15,2.5,'#e7edf5');F(-8,3,15,3,'#515a6b');for(const x of[-6,-3,0])F(x,-6,1,12,'#46506a');
 F(6,-7.5,3.5,15,'#d9a441');F(6,-7.5,3.5,2,'#ffd479');F(9.5,-6,2,12,link||val?'#fff':'#fff0b0');g.restore();
 F(255.5,125,3,8,'#46506a');F(250,132,14,2.5,'#6f7a88');disc(257,125,2.4,'#d9a441');
 disc(257+c*11,125+n*11,link||val?11:6,'rgba(255,248,200,'+(link||val?.45:.18)+')');
 lookouts()}
function lookouts(){F(335,196,23,3,'#8d97a6');for(let k=0;k<10;k++)F(335+k*1.4,208-k*.9,2,1.4,'#6f7a88');F(356.5,180,1,16,'#aab4c0');F(346,180,.7,16,'#8d97a6');F(335,180,22.5,1,'#aab4c0');
 VG.forEach((v,i)=>{const a=actorState('w',i),on=a.anim!=='idle',d=a.dir||v.d,br=Math.round(Math.sin(t*2.2+(6+i)*1.7))*.4;
  man(v.x,v.y,'#9b6cff',d,{i:6+i,na:on});g.save();g.translate(v.x,v.y);g.scale(SC,SC);
  if(on){F(d>0?1:-4.5,-11.2+br,3.5,2,'#f4f7fb');F(d>0?4:-5.5,-11.6+br,1.5,1.8,'#f1c9a0')}
  if(i===0){if(on)for(let k=0;k<14;k++){const h=k<5?1.5:k<10?2:2.6;F(d*(2+k*.8)-.6,-13.6+br+k*.36-h/2,1.4,h,k===13?'#bfeaff':k%5===4?'#8a6a24':'#d9a441')}else{F(-6,-6.4+br,11,1.6,'#d9a441');F(4,-6.8+br,2,2.4,'#8a6a24')}}
  if(i===1){if(on){const x=d>0?1.5:-6.5;F(x,-16+br,5,1.8,'#14161f');F(x,-13.9+br,5,1.8,'#2c3142');F(d>0?6.2:-7.2,-16.2+br,1,4.3,'#bfeaff')}else{F(-2.4,-9.6+br,2.1,2.4,'#14161f');F(.3,-9.6+br,2.1,2.4,'#14161f');F(-2,-11.5+br,.4,2,'#14161f');F(1.6,-11.5+br,.4,2,'#14161f')}}
  if(i===2){const x=on?(d>0?3:-8):-6.5,y=on?-13.5+br:-8+br;F(x,y,5,6.4,'#14161f');F(x+.6,y+.6,3.8,5.2,on?'#0a3a46':'#1c2430');if(on)for(let k=0;k<3;k++)F(x+1,y+1.4+k*1.5,1.5+hs(k+Math.floor(t*6))*1.6,.6,'#7fe9ff')}
  if(a.flash){F(d*13-.4,-17,.9,4,'#fff');F(d*13-2,-15.4,4,.9,'#fff')}
  g.restore()})}
const bobOf=i=>{const tt=t-tug-(CH.length-1-i)*.14;return tt>0&&tt<.5?-Math.round(3*Math.sin(tt/.5*Math.PI)):0};
function trail(){const L=CH.length,Q_=CH.map((c,i)=>[cxOf(c),byOf(c)+bobOf(i)]);
 for(let i=1;i<L;i++){const a=Q_[i-1],b=Q_[i],x1=a[0]+20,y1=a[1]-10,x2=b[0]-20,y2=b[1]-10,v=(t-tug-(L-1-i)*.14)/.5;
  chainL(x1,y1,x2,y2,Math.max(250,Math.hypot(x2-x1,y2-y1)+14),SEA+2,v>0&&v<1?1-v:null)}
 Q_.forEach(([x,y],i)=>{chest(x,y,{lock:1,heat:cl(1-Math.abs(x-490)/900,0,1)});
  for(const d of[i?-21:null,i<L-1?21:null])if(d!=null){disc(x+d,y-10,4,'#c3ccda');disc(x+d,y-10,2,'#2b303c')}
  if(Math.sin(t*2+i*1.7)>.4)R(Math.round(x)-1,y-13,2,2,'#fff6b0')})}
const BOOKC=['#7d3f34','#3f5f48','#7a6433','#3d5370','#5c3d63','#8a5a34','#496b5b','#6d4230'];
// ---------- estado UTXO: slots persistentes que cambian por diff en cada bloque
const UT={slots:null,n:-1,at:-9,in:0,out:0};
const COH=[{l:'GRANDES',step:7,w:5,h:10,c:['#5a2c24','#2c3f33','#2f3a52','#4a2f48']},
 {l:'MEDIAS',step:5,w:3,h:7,c:['#8a5a34','#496b5b','#7a6433','#3d5370','#7d3f34']},
 {l:'DUST',step:3,w:1,h:3,c:['#cdbf9c','#a99c7e','#8f8a78']}];
const bookCol=(m,r)=>COH[m].c[Math.floor(r*COH[m].c.length)];
// sala en coordenadas propias 640×360; en el mundo ocupa 256×144 desde (736,250)
const UX=736,UY=250,UK=.4,CX=275,HW=215;
const P3=(sd,d,y)=>{const k=1/(1+d*1.4);return[CX+sd*HW*k,133+(y-133)*k]};
const QD=(p,c)=>{g.fillStyle=c;g.beginPath();p.forEach((v,i)=>i?g.lineTo(v[0],v[1]):g.moveTo(v[0],v[1]));g.fill()};
const strip=(sd,a,b,y0,y1,c)=>QD([P3(sd,a,y0),P3(sd,b,y0),P3(sd,b,y1),P3(sd,a,y1)],c);
function utInit(){UT.slots=[];
 for(const sd of[-1,1])for(let r=0;r<6;r++){const m=r>>1,dw=[.03,.023,.016][m];
  for(const bay of[.015,.348,.681])for(let d=bay;d+dw<=bay+.305;d+=dw*1.08){const id=UT.slots.length+1,
    h=[34,26,12][m]+hs(id+1)*[9,8,6][m],base=86+r*48,a=P3(sd,d,base),b=P3(sd,d+dw,base-h),x=Math.min(a[0],b[0]);
   UT.slots.push({m,sd,d,dw,h,base,x:UX+x*UK,y:UY+a[1]*UK,w:Math.abs(b[0]-a[0])*UK,col:bookCol(m,hs(id)),st:hs(id+5)<.11?'empty':'present',was:null,
    wx:0});UT.slots[UT.slots.length-1].hh=(a[1]-P3(sd,d,base-h)[1])*UK}}}
function txIO(n,i,v){return hs(n*31+i)>.75?[1,Math.max(2,Math.round((v-80)/31))]:[Math.max(1,Math.round((v-73)/68)),2]}
function utApply(n,x,seed=n){if(!UT.slots)utInit();const S=UT.slots;
 S.forEach(s=>{if(s.st=='spent')s.st='empty';else if(s.st=='new')s.st='present';s.was=null});
 let IN=0,OUT=1; // la coinbase crea una salida sin gastar ninguna
 SEL.forEach((x,i)=>{const[a,b]=txIO(n,i,x.f.vb);IN+=a;OUT+=b});
 if(x){IN=x.totalInputs;OUT=x.totalOutputs}
 const pick=(a,k,salt)=>a.map((s,i)=>[hs(salt+i*1.37),s]).sort((x,y)=>x[0]-y[0]).slice(0,k).map(x=>x[1]);
 const k=cl(Math.round(IN/4),4,14),gone=pick(S.filter(s=>s.st=='present'),k,seed*7.1+1),m=Math.max(2,k+cl(OUT-IN,-3,3));
 const empty=S.filter(s=>s.st=='empty');
 gone.forEach(s=>{s.st='spent';s.was=s.col});
 [...pick(gone,m,seed*3.3+2),...pick(empty,Math.max(0,m-gone.length),seed*5.9+3)].forEach((s,i)=>{s.st='new';s.col=bookCol(s.m,hs(seed*11+i))});
 UT.n=n;UT.at=t;if(!x){UT.in=IN;UT.out=OUT}}
function book(s,col,dy){const{sd,d,dw,h,base,m}=s,t0=base-h+dy,b0=base+dy;
 strip(sd,d,d+dw,t0,b0,col);
 if(m===2){strip(sd,d,d+dw,t0,t0+2,'#ffe08a');strip(sd,d,d+dw*.35,t0+2,b0,'rgba(255,255,255,.22)');return}
 strip(sd,d,d+dw*.28,t0,b0,'rgba(255,255,255,.2)');strip(sd,d+dw*.74,d+dw,t0,b0,'rgba(0,0,0,.32)');
 strip(sd,d,d+dw,t0,t0+1.6,'#efe6d0');strip(sd,d,d+dw,t0+5,t0+6.6,'#e0b64a');strip(sd,d,d+dw,b0-7,b0-5.6,'#e0b64a');
 if(!m)strip(sd,d+dw*.2,d+dw*.8,t0+11,t0+19,'#efe6d0')}
function utBooks(){const age=Math.max(0,t-UT.at);
 for(const s of UT.slots){
  if(s.st==='spent'){if(s.was&&age<.65){g.globalAlpha=1-age/.8;book(s,s.was,age*14);strip(s.sd,s.d,s.d+s.dw,s.base-s.h+age*14,s.base+age*14,'rgba(230,60,50,.7)');g.globalAlpha=1}
    if(age<1.5)strip(s.sd,s.d,s.d+s.dw,s.base-3,s.base,'#dc5046')}
  else if(s.st==='new'&&age>=.85){book(s,s.col,-(1-cl((age-.85)/.25,0,1))*9);const f=1-(age-.85)/.65;
    if(f>0)strip(s.sd,s.d,s.d+s.dw,s.base-s.h-3,s.base,(s.m<2?'rgba(120,255,160,':'rgba(255,200,90,')+(f*.7).toFixed(2)+')')}}}
const ell=(x,y,a,b,c)=>{g.fillStyle=c;g.beginPath();g.ellipse(x,y,a,b,0,0,7);g.fill()};
function utLamp(x,y,k){F(x-.6*k,y-14*k,1.2*k,14*k,'#8d97a6');ell(x,y+9*k,22*k,22*k,'rgba(255,190,90,.13)');F(x-8*k,y,16*k,3*k,'#3a4356');F(x-6*k,y+3*k,12*k,13*k,'#ffb84a');F(x-3*k,y+4*k,6*k,11*k,'#fff0b0');for(const q of[-6,-.5,5])F(x+q*k,y+3*k,1.2*k,13*k,'#2a2f3a');F(x-8*k,y+16*k,16*k,3*k,'#3a4356')}
function utScene(){ // Biblioteca de Alejandría (estática, se cachea)
 const lg=(x0,y0,x1,y1,...cs)=>{const q=g.createLinearGradient(x0,y0,x1,y1);cs.forEach((c,i)=>q.addColorStop(i/(cs.length-1),c));return q},
 arch=(r,c)=>{g.fillStyle=c;g.beginPath();g.moveTo(CX-r,212);g.lineTo(CX-r,142);g.arc(CX,142,r,Math.PI,0);g.lineTo(CX+r,212);g.fill()},
 line=(a,b,c,d,col,w)=>{g.strokeStyle=col;g.lineWidth=w;g.beginPath();g.moveTo(a,b);g.lineTo(c,d);g.stroke()};
 F(0,0,640,360,lg(0,0,0,360,'#2a170f','#66401f','#24140d'));
 for(let y=0;y<360;y+=18)for(let x=(y/18%2)*16-16;x<640;x+=32){F(x,y,31,.8,'rgba(255,214,150,.14)');F(x,y,.8,17,'rgba(0,0,0,.3)')}
 // bóveda con casetones
 QD([[60,0],[490,0],[365,95],[185,95]],lg(0,0,0,95,'#160d18','#7a4d28'));
 for(let i=0;i<=10;i++)line(60+i*43,0,185+i*18,95,'rgba(232,182,76,.6)',1.2);
 for(let i=1;i<5;i++){const k=i/5,y=95*k;g.strokeStyle='#e8b64c';g.lineWidth=3-k*2;g.beginPath();g.moveTo(60+125*k,y);g.quadraticCurveTo(CX,y+18*(1-k),490-125*k,y);g.stroke()}
 // muro del fondo y cámara de maduración (100 huecos)
 F(185,95,180,120,lg(0,95,0,215,'#d9b97e','#8a6236'));
 F(203,104,144,110,'#e8b64c');F(205,106,140,106,'#140c08');
 for(let r=0;r<5;r++){const y=126+r*21.2;F(205,y,140,2,'#9a6432');F(205,y,140,.6,'#f0c566')}
 for(const x of[195,355]){F(x-6,104,12,108,lg(x-6,0,x+6,0,'#8a744e','#fff6de','#a58c60'));for(const i of[-3,0,3])F(x+i,110,.8,96,'rgba(110,80,40,.5)');
  QD([[x-10,96],[x+10,96],[x+6,110],[x-6,110]],'#e8b64c');F(x-9,207,18,4,'#e8b64c');F(x-10,211,20,5,'#cdae74')}
 QD([[194,93],[CX,58],[CX,58],[356,93]],'#efe0bd');QD([[209,91],[CX,64],[CX,64],[341,91]],'#b98f55');
 for(let a=0;a<9;a++){const q=Math.PI*(1+a/8);line(CX,84,CX+Math.cos(q)*19,84+Math.sin(q)*15,'#ffe08a',1.2)}ell(CX,83,7,7,'#ffd23f');
 F(194,91,162,12,'#f3e6c4');F(194,102,162,2,'#9a7a48');txt('ΒΙΒΛΙΟΘΗΚΗ',CX,100,'#6b3a1c',9);
 F(232,212,86,3,'#f3e6c4');F(224,215,102,3,'#cdae74');
 F(222,213,106,11,'#e8b64c');F(224,214.5,102,8,'#2a140a');txt('COINBASE BLOQUEADAS',CX,221,'#ffe08a',7.5);
 // suelo de mármol, alfombra y mosaico
 const P=(u,d)=>{const k=1/(1+d*1.4);return[CX+u*230*k,133+227*k]};
 for(let i=0;i<9;i++)for(let j=0;j<10;j++){const a=i*.14,u=-1+j/5;QD([P(u,a),P(u+.2,a),P(u+.2,a+.14),P(u,a+.14)],(i+j)%2?'#e6d3a6':'#8c5636')}
 QD([P(-.19,0),P(.19,0),P(.19,1.26),P(-.19,1.26)],'#e8b64c');QD([P(-.16,0),P(.16,0),P(.16,1.26),P(-.16,1.26)],'#8e1f2a');
 ell(CX,318,82,25,'#e8b64c');ell(CX,318,76,22,'#1f4a7a');for(let a=0;a<16;a++){const q=a*Math.PI/8;line(CX,318,CX+Math.cos(q)*(a%2?52:74),318+Math.sin(q)*(a%2?15:21),'#f0c566',1.4)}ell(CX,318,38,11,'#efe0bd');
 // estanterías laterales (los libros conservan su sitio)
 for(const sd of[-1,1]){strip(sd,0,1,34,336,'#2a140a');
  for(const s of UT.slots)if(s.sd===sd&&s.st==='present')book(s,s.col,0);
  for(let r=0;r<=6;r++){const y=38+r*48;strip(sd,0,1,y,y+7,'#7a4a22');strip(sd,0,1,y,y+2,'#f0c566');strip(sd,0,1,y+7,y+10,'rgba(0,0,0,.5)')}
  for(const d of[0,.335,.668,.984]){strip(sd,d,d+.016,30,338,'#e3d0a6');strip(sd,d,d+.005,30,338,'#fff6de');strip(sd,d-.005,d+.022,30,43,'#e8b64c');strip(sd,d-.005,d+.022,327,338,'#e8b64c')}
  strip(sd,0,1,21,36,'#efe0bd');strip(sd,0,1,21,25,'#e8b64c');for(let d=.02;d<.98;d+=.06)strip(sd,d,d+.022,28,35,'#8e1f2a')}
 // ánforas con rollos
 for(const x of[92,458]){ell(x,342,27,6,'rgba(0,0,0,.4)');for(let i=0;i<4;i++){const y=292+hs(i+x)*9;F(x-9+i*5,y,4,24,'#f1dfae');F(x-9+i*5,y+4,4,2,'#c0392b')}
  ell(x,329,15,17,'#b5562f');ell(x-5,324,3.5,9,'rgba(255,220,180,.4)');F(x-8,309,16,8,'#b5562f');F(x-11,307,22,4,'#e8b64c');F(x-14,328,28,3,'#2a140a')}
 // estela, cartela y vitrinas
 F(3,30,53,306,lg(3,0,56,0,'#f3e6c4','#a88c5c'));F(2,30,55,7,'#e8b64c');F(2,329,55,7,'#e8b64c');
 [['GRANDES','mucho valor'],['MEDIAS','valor medio'],['DUST','polvo']].forEach(([a,b],m)=>{const y=48+m*96;F(6,y,49,74,'#e8b64c');F(8,y+2,45,70,'#2a140a');
  txt(a,30.5,y+19,'#ffe08a',10);txt(b,30.5,y+32,'#e9e3d0',6.5);txt('₿',30.5,y+62,'#f7931a',26)});
 F(187,6,176,44,'#e8b64c');F(190,9,170,38,'#2a140a');txt('SALA UTXO',CX,28,'#ffe08a',18);txt('salidas aún sin gastar',CX,42,'#e9e3d0',8.5);
 F(496,32,138,160,'#e8b64c');F(500,36,130,152,'#10231c');F(496,200,138,82,'#9a6432');F(499,203,132,76,'#2b170c');
 for(let r=0;r<5;r++){for(let c=0;c<13;c++){const x=507+c*9.7,y=211+r*15;ell(x,y,4.4,4.4,hs(r*13+c)>.4?'#f1dfae':'#c9a86c');ell(x,y,1.6,1.6,'#6b4424')}F(499,217+r*15,132,1.6,'#e8b64c')}
 for(const x of[499,628])for(const y of[35,186])F(x,y,3,3,'#fff6de')}
function utLectern(){const on=!!lkBook(),x=CX;g.save();g.translate(UX,UY);g.scale(UK,UK);
 ell(x,324,36,9,'rgba(0,0,0,.45)');ell(x,320,31,8,'#cdae74');ell(x,316,23,6,'#f3e6c4');
 QD([[x-9,316],[x+9,316],[x+5,292],[x-5,292]],'#b8862e');F(x-2,292,2,23,'#ffe9a0');ell(x,305,9,4,'#e8b64c');
 ell(x,278,on?62:44,on?36:24,'rgba(255,228,140,'+(on?.26:.1)+')');
 QD([[x-38,294],[x+38,294],[x+32,268],[x-32,268]],'#6b2f16');
 QD([[x-34,291],[x-1,293],[x-1,270],[x-29,266]],'#fff6da');QD([[x+34,291],[x+1,293],[x+1,270],[x+29,266]],'#efdcae');
 for(let i=0;i<5;i++){const y=272+i*3.8,hot=on&&Math.floor(t*8)%5===i;for(const q of[-27,5])F(x+q,y,22,1.2,hot?'#14a05a':'#80643c')}
 if(on){const a=t*7%Math.PI,c=Math.cos(a),h=Math.sin(a)*11;QD([[x,292],[x+32*c,290-h],[x+28*c,266-h],[x,270]],'rgba(255,251,230,.9)')}
 F(x-1,269,2,26,'#c0392b');F(x-21,295,42,12,'#e8b64c');F(x-19,297,38,8,'#2a140a');txt('ÍNDICE',x,304,'#ffe08a',8);g.restore()}
function utRoom(){if(!UT.slots)utInit();
 F(731,244,266,155,'#2a170f');F(733,246,262,151,'#c99a45');for(let x=737;x<994;x+=12){F(x,247,1.6,1.6,'#e7edf5');F(x,394.6,1.6,1.6,'#e7edf5')}
 if(!UT.cv){UT.cv=document.createElement('canvas');UT.cv.width=1920;UT.cv.height=1080}
 if(UT.cs!==UT.slots||UT.ck!==UT.at){UT.cs=UT.slots;UT.ck=UT.at;const g0=g;g=UT.cv.getContext('2d');g.setTransform(3,0,0,3,0,0);utScene();g=g0}
 g.drawImage(UT.cv,UX,UY,256,144);
 g.save();g.translate(UX,UY);g.scale(UK,UK);utBooks();
 for(const[x,y,k]of[[135,22,1.3],[415,22,1.3],[212,68,.7],[338,68,.7]])utLamp(x,y,k*(1+.02*Math.sin(t*5+x)));
 utGlow();utStamp();g.restore()}
// tubería de información: el set UTXO ⇄ control de validez de la lonja
const CHK=.27; // cada tx se comprueba justo antes de salir de la tolva a la balanza
function checking(){const q=qt(cp);return (dataMode==='sim'||RP)?SEL.findIndex(x=>q>=x.t0-CHK&&q<x.t0):-1}
// ejemplo de rechazo, solo en SIMULADO: no entra en SEL ni suma vB ni fees
function badTx(){const q=qt(cp);return dataMode==='sim'&&q>=4.4&&q<6.2?(q-4.4)/1.8:-1}
function rejected(way){const u=badTx();if(u<0)return;const dbl=Math.abs(cn)%2===0,no=u>.3,red='#ff5a4e';
 if(u<.55)for(let j=0;j<3;j++){const v=(u*4+j/3)%1,d=along(way,no?v:1-v);R(d[0]-2,d[1]-2,4,4,no?red:'#ffffff')}
 R(930,166,98,40,no?red:'#3f9cff');R(932,168,94,36,no?'#2a0a0c':'#07182e');
 txt('EJEMPLO SIMULADO',979,176,'#cfe8ff',6);
 txt(!no?'COMPROBANDO…':dbl?'✗ ENTRADA YA GASTADA':'✓ ENTRADA SIN GASTAR',979,185,!no?'#8fc4ff':dbl?red:'#9affc8',6);
 if(no&&!dbl)txt('✗ FIRMA NO VÁLIDA',979,193,red,6);
 if(no)txt(dbl?'RECHAZADA: DOBLE GASTO':'RECHAZADA',979,201,red,6);
 const k=cl((u-.55)/.45,0,1),x=974+120*k,y=214+90*k-55*Math.sin(Math.PI*k);
 R(x,y,12,7,red);R(x-4,y+1,4,5,'#b8362e');R(x+8,y+1,2,2,'#111');
 if(no&&u<.55){g.strokeStyle='#fff';g.lineWidth=2;g.beginPath();g.moveTo(x,y-1);g.lineTo(x+12,y+9);g.moveTo(x+12,y-1);g.lineTo(x,y+9);g.stroke()}}
// control de tx en REAL: las entradas del bloque se buscan en el set UTXO (los peces son solo una muestra)
function realCheck(k,u,done,n){const b=RP?RT.rb:RT.b,IN=b?.extras?.totalInputs,nf=x=>x.toLocaleString(LOC());
 F(928,154,102,11,'#d9a441');F(928,154,102,1,'#ffe9a0');F(931,157,96,11,'#3f9cff');F(932,158,94,14,'#07182e');
 if(IN==null){txt('CONTROL DE TX',979,166,'#8fc4ff',7);txt('SIN DATOS',979,192,'#8d97a6',8);return}
 const f=RP?cl((done+(k>=0?u:0))/(n||1),0,1):1;
 txt('CONTROL DE TX #'+b.height,979,165,'#8fc4ff',6);
 txt(RP?n+' peces = muestra de '+nf(RT.n)+' tx':'último bloque minado',979,173,'#9fb0c4',4.4);
 const cell=i=>[989+(i%7)*5,177+Math.floor(i/7)*4.2];
 for(let i=0;i<21;i++){const[x,y]=cell(i);F(x,y,4,3.2,'#1c3350')}
 for(let j=0;j<4;j++){const a=t*(f<1?1.8:.6)+j/4,ph=a%1,[x,y]=cell(Math.floor(hs(Math.floor(a)*7.3+j)*21)),q=ph/.7,y0=177+j*3.1;
  if(q<1){const px=936+(x-936)*q,py=y0+(y-y0)*q;F(px,py,6,2.6,'#f3eedc');F(px+1,py+.9,4,.7,'#a8323a')}else{F(x,y,4,3.2,'#3dff8a');txt('✓',x+2,y+3,'#04210f',4)}}
 txt('ENTRADAS',950,193,'#ff9a8a',4.2);txt('SET UTXO',1006,193,'#ffe08a',4.2);
 txt(nf(Math.round(IN*f))+' / '+nf(IN)+' ✓',979,199,'#9affc8',6);
 F(935,200,88,1.4,'#1c3350');F(935,200,88*f,1.4,'#3dff8a');
 txt(f<1?'¿cada entrada está en el set UTXO?':'✓ todas estaban en el set UTXO',979,204.5,'#cfe8ff',4)}
function utWire(){const way=[[996,300],[1020,300],[1020,204]],k=checking(),real=(dataMode!=='sim'&&!RP);
 const seg=(w,c)=>way.slice(1).forEach((b,i)=>{const a=way[i];R(Math.min(a[0],b[0])-w/2,Math.min(a[1],b[1])-w/2,Math.abs(b[0]-a[0])+w,Math.abs(b[1]-a[1])+w,c)});
 seg(10,'#3a2a12');seg(8,'#d9a441');seg(5,'#0b2038');seg(2,k<0?'#2b69ad':'#7fd4ff');for(const y of[212,250,288]){F(1014,y,12,4,'#d9a441');F(1014,y,12,1,'#ffe9a0')}
 disc(1020,300,6,'#d9a441');disc(1020,300,3,'#7fd4ff');F(992,292,5,16,'#d9a441');F(992,292,5,1,'#ffe9a0');if(k<0){const a=along(way,(t*.25)%1);disc(a[0],a[1],1.5,'#4f86c0')}
 if(real&&RT.b)for(let j=0;j<4;j++){const v=(t*.5+j/4)%1,a=along(way,1-v),c=along(way,(v+.5)%1);disc(a[0],a[1],2,'#fff');disc(c[0],c[1],2,'#9affc8')}
 if(k>=0){const u=(qt(cp)-SEL[k].t0+CHK)/CHK;for(let j=0;j<3;j++){const v=(u*1.5+j/3)%1;
   const q=along(way,u<.5?1-v:v);disc(q[0],q[1],5,u<.5?'rgba(255,255,255,.22)':'rgba(154,255,200,.25)');disc(q[0],q[1],2.5,u<.5?'#ffffff':'#9affc8')}} // blanco: pregunta · verde: respuesta
 txt('INFO UTXO',1000,249,'#8fc4ff',6);
 // control de validez sobre la tolva
 const q=qt(cp),n=SEL.length,done=real?0:SEL.filter(x=>q>=x.t0).length,u=k<0?0:(q-SEL[k].t0+CHK)/CHK,all=n&&done===n;
 F(928,163,102,45,'#d9a441');F(928,163,102,1,'#ffe9a0');F(931,166,96,39,'#3f9cff');F(932,167,94,37,'#07182e');F(975,208,10,4,'#d9a441');
 F(932,167+(t*14)%35,94,1.5,'rgba(127,212,255,.13)');disc(937,173,2.2,k>=0?(Math.sin(t*14)>0?'#7fd4ff':'#2b69ad'):all?'#3dff8a':'#56708f');
 if(dataMode==='sim')txt('CONTROL DE TX',979,176,'#8fc4ff',7);
 if(dataMode!=='sim')realCheck(k,u,done,n);
 else if(k>=0){txt('✓ ENTRADA SIN GASTAR',979,185,u>.35?'#9affc8':'#56708f',6);txt('✓ FIRMA CORRECTA',979,193,u>.7?'#9affc8':'#56708f',6);txt('TX '+(k+1)+'/'+n,979,201,'#cfe8ff',6)}
 else{txt(all?'✓ '+done+'/'+n+' VÁLIDAS':'ESPERANDO TX',979,190,all?'#9affc8':'#56708f',7)}
 if(dataMode==='sim'&&n){const c=86/n;for(let i=0;i<n;i++)F(936+i*c,202,Math.max(.6,c-.6),2,i<done?'#3dff8a':i===k?'#ffffff':'#1c3350')}
 if(k>=0){blob([[975,212],[985,212],[1003,230],[957,230]],'rgba(127,212,255,.13)');if(u>.6){disc(996,219,7,'#0d3a25');disc(996,219,5.5,'#1f9f5f');txt('✓',996,222,'#fff',9)}}
 rejected(way)}
function utStamp(){ // tablero con el diff del último bloque, en coordenadas de la sala
 txt('ESTADO UTXO',565,54,'#ffd27a',14);F(510,61,110,1.5,'#3f6b55');
 const sim=dataMode==='sim',b=sim?null:RP?RT.rb:RT.b,e=b?.extras,f=v=>v.toLocaleString(LOC());
 if(sim?UT.n<0:e?.totalInputs==null)return txt(sim?'ESPERANDO BLOQUE':'ESPERANDO DATOS',565,120,'#8d97a6',11);
 const IN=sim?UT.in:e.totalInputs,OUT=sim?UT.out:e.totalOutputs,d=OUT-IN;
 txt('BLOQUE #'+(sim?blockNum()-cn+UT.n:b.height),565,76,'#e9e3d0',11);
 txt(sim?String(blockHash(UT.n)):'…'+b.id.slice(-14),565,89,'#9fc8e6',8);
 txt('−'+f(IN),565,112,'#ff9a8a',18);txt('entradas (gastadas)',565,123,'#ff9a8a',8);
 txt('+'+f(OUT),565,146,'#8dffb0',18);txt('salidas creadas',565,157,'#8dffb0',8);
 txt('saldo '+(d>=0?'+':'−')+f(Math.abs(d)),565,171,'#e9e3d0',8);
 if(e?.utxoSetSize)txt(f(e.utxoSetSize)+' UTXO en total',565,183,'#ffd27a',8)}
// qué salida se está consultando ahora mismo
function lkBook(){const k=checking(),u=badTx();if(k<0&&u<0)return null;const gone=u>=0&&Math.abs(cn)%2===0,list=UT.slots.filter(v=>v.m<2&&(gone?v.st==='empty':v.st==='present'));
 return list.length?{k,u,gone,v:list[Math.floor(hs(cn*13+(k<0?99:k))*list.length)]}:null}
function utGlow(){const rad=(x,y,r0,r,a,b)=>{const q=g.createRadialGradient(x,y,r0,x,y,r);q.addColorStop(0,a);q.addColorStop(1,b);g.fillStyle=q;g.fillRect(0,0,640,360)};
 for(const[x,y,r]of[[135,30,140],[415,30,140],[212,75,75],[338,75,75]])rad(x,y,0,r,'rgba(255,190,95,'+(.17+.02*Math.sin(t*5+x))+')','rgba(255,170,80,0)');
 for(let i=0;i<40;i++){const x=70+hs(i)*420+Math.sin(t*.5+i)*8,y=40+(hs(i+5)*300+t*(3+hs(i+2)*5))%300;F(x,y,1.8,1.8,'rgba(255,230,170,'+(.12+.28*Math.abs(Math.sin(t+i)))+')')}
QD([[262,48],[288,48],[345,318],[205,318]],'rgba(255,226,160,.07)');
 for(const x of[187,363]){g.save();g.translate(0,34);rad(x,188,0,62,'rgba(255,150,50,.34)','rgba(255,120,30,0)');F(x-2,200,4,18,'#b8862e');F(x-8,217,16,3,'#e8b64c');QD([[x-10,194],[x+10,194],[x+5,202],[x-5,202]],'#e8b64c');
  for(let i=0;i<5;i++)ell(x+Math.sin(t*9+i*2+x)*i*.8,192-i*4.2,6-i,7-i,['#d9431e','#f26a1b','#f7931a','#ffd23f','#fff3b0'][i]);g.restore()}
 rad(320,190,170,400,'rgba(0,0,8,0)','rgba(0,0,8,.45)')}
// haz de consulta: tubo ⇄ atril índice ⇄ libro
function utLookup(){const L=lkBook(),h=L||MARI.hit;if(!h)return;const age=L?0:t-h.at;if(age<0||age>.6)return;
 const{v,gone,k,u}=h,bad=k<0&&(gone||u>.3),back=k>=0&&L?(qt(cp)-SEL[k].t0+CHK)/CHK>=.5:true,col=bad?'#ff5a4e':back?'#9affc8':'#7fe9ff',
 bx=v.x+v.w/2,by=v.y-v.hh/2,ix=UX+CX*UK,iy=UY+272*UK,Q=(a,c,b,q)=>[0,1].map(i=>(1-q)*(1-q)*a[i]+2*q*(1-q)*c[i]+q*q*b[i]),
 pt=q=>q<.5?Q([992,300],[930,394],[ix,iy],q*2):Q([ix,iy],[(ix+bx)/2,by-36],[bx,by],q*2-1);
 g.save();g.globalAlpha=1-age/.6;g.strokeStyle=col;g.beginPath();g.moveTo(992,300);for(let i=1;i<=40;i++)g.lineTo(...pt(i/40));
 g.globalAlpha*=.22;g.lineWidth=4;g.stroke();g.globalAlpha/=.22;g.lineWidth=.7;g.stroke();
 for(let j=0;j<6;j++){const q=(t*1.2+j/6)%1,a=pt(back?1-q:q);disc(a[0],a[1],1.7,col)}
 ell(bx,by,10,11,bad?'rgba(255,90,78,.3)':'rgba(127,233,255,.3)');g.lineWidth=1;g.strokeRect(v.x-1,v.y-v.hh-1,v.w+2,v.hh+2);
 txt(bad?'✗':'✓',bx,v.y-v.hh-3,col,9);g.restore()}
// llegada del reporte: lo gastado sale, lo creado entra y la coinbase va a la cámara
function utDiff(){const a=t-UT.at;if(!(dataMode==='sim'||RP)||UT.n<0||a<0||a>2.8)return;const ix=846,iy=358,
 fly=(x0,y0,x1,y1,k,c)=>{if(k<=0||k>=1)return;for(let j=0;j<3;j++){const q=cl(k-j*.07,0,1);disc(x0+(x1-x0)*q,y0+(y1-y0)*q-Math.sin(q*Math.PI)*18,2.2-j*.6,c)}};
 UT.slots.forEach((s,i)=>{const x=s.x+s.w/2,y=s.y-s.hh/2;if(s.st==='spent')fly(x,y,ix,iy,a/.9-hs(i)*.2,'#ff6a5e');else if(s.st==='new')fly(ix,iy,x,y,(a-.5)/.9-hs(i)*.2,'#7dffb0')});
 const[bx,by]=cbXY(UT.n);fly(ix,iy,UX+(bx+3)*UK,UY+(by+9)*UK,(a-.7)/.95,'#ffd23f');
 g.globalAlpha=Math.min(1,2.8-a);R(808,376,76,17,'rgba(12,8,6,.85)');txt('−'+UT.in,822,383,'#ff9a8a',6.5);txt('+'+(UT.out-1),848,383,'#8dffb0',6.5);txt('+CB',872,383,'#ffd23f',6.5);txt('REPORTE APLICADO',846,390,'#ffe9a0',4.5);g.globalAlpha=1}
// tubo neumático: prensa → sala UTXO; lleva el reporte en cuanto se sella el cofre
function utChute(){const way=[[705,234],[705,243],[798,243],[798,257]],u=(cp-T_FOUND-.2)/1.3,on=(dataMode==='sim'||RP)&&u>=0&&u<1;
 const seg=(w,c)=>way.slice(1).forEach((b,i)=>{const a=way[i];F(Math.min(a[0],b[0])-w/2,Math.min(a[1],b[1])-w/2,Math.abs(b[0]-a[0])+w,Math.abs(b[1]-a[1])+w,c)});
 seg(10,'#3a2a12');seg(8,'#d9a441');seg(5,on?'#3b5f6a':'#0b2038');F(708,240,87,.8,'rgba(255,255,255,.35)');
 for(const x of[722,750,778]){F(x,237,4,12,'#b8862e');F(x,237,4,1,'#ffe9a0')}
 for(const[x,y]of[[705,243],[798,243]]){disc(x,y,6,'#d9a441');disc(x,y,2.6,on?'#9ff0d0':'#4a3410')}
 F(697,232,16,3,'#d9a441');F(697,232,16,1,'#ffe9a0');F(791,256,14,4,'#d9a441');F(793,260,10,1.5,'#14100a');
 if(!on)return;
 const path=way.slice();for(let i=1;i<=16;i++){const q=i/16,m=1-q;path.push([m*m*798+2*m*q*790+q*q*846,m*m*257+2*m*q*342+q*q*358])}
 for(let j=4;j;j--){const a=along(path,cl(u-j*.028,0,1));disc(a[0],a[1],4-j*.6,'rgba(255,233,160,'+(.5-j*.09)+')')}
 const[x,y]=along(path,u),k=.55+.75*cl((u-.55)/.45,0,1);
 disc(x,y,13*k,'rgba(255,233,160,.3)');g.save();g.translate(x,y);g.scale(k,k);tag(0,0,true);g.restore()}
function drawUTXO(){utRoom();coinbaseBooks();const f=MARI.wy>UY+318*UK;if(f)utLectern();librarian();if(!f)utLectern();utLookup();utChute();utDiff();utWire()}
let NHR=0; // hashrate total de la red en H/s (0 = sin datos)
function hrScreen(){const live=NHR>0,sim=dataMode==='sim',v=live?NHR:sim?1e21:0;
 F(171,240.5,54,17,'#6f7a88');F(172,241.5,52,15,'#03130c');F(172,241.5,52,.8,'#ffb83a');
 txt('HASHRATE TOTAL DE LA RED',198,246,'#ffb83a',3.4);
 txt(v?(live?'':'≈ ')+(v/1e21).toLocaleString(LOC(),{maximumFractionDigits:2})+' ZH/s':'SIN DATOS',198,252.5,v?'#3dff8a':'#8d97a6',6.5);
 txt(live?Math.round(v/1e9).toLocaleString(LOC())+' GH/s':sim?'EJEMPLO · SIN CONEXIÓN':'ESPERANDO CONEXIÓN',198,256,'#9fc8e6',2.9)}
const blockNum=()=>H0+CH.length-(thrown===cn?1:0); // altura del bloque en curso
function txt(s,x,y,c,z){g.font='700 '+z+'px "Courier New",monospace';g.textAlign='center';g.fillStyle=c;g.fillText(s,x,y);g.textAlign='left'}
function tag(x,y,paid){if(paid)R(x-14,y-2,28,12,'rgba(255,220,100,.35)');F(x-11,y-10,22,21,'#5a3d24');F(x-10,y-9,20,19,'#f3e6c4');
 F(x-8,y-7,16,1.6,'#1d3550');F(x-8,y-4,16,2.8,'#a8323a');F(x-8,y,16,2.8,'#1f7a4a');F(x-8,y+4,16,4.5,'#e8b64c');F(x-6,y-3,3,.9,'#fff');F(x-6,y+1,3,.9,'#fff');F(x-5,y,.9,3,'#fff');
 if(paid){disc(x+9,y+8,5,'#0d5a34');disc(x+9,y+8,3.8,'#2fbf72');txt('✓',x+9,y+10.2,'#fff',6)}}
const VAULT=[]; // coinbases selladas, la más nueva primero
// coinbases bloqueadas: 100 libros sellados (madurez de 100 bloques); cada uno conserva su hueco
const cbXY=n=>{const i=((n%100)+100)%100;return[208+(i%20)*6.7,107+Math.floor(i/20)*21.2]};
function coinbaseBooks(){const real=dataMode!=='sim'&&!RP,v=real?null:VAULT.find(o=>o.n<UT.n||(o.n===UT.n&&t-UT.at>1.6)),last=real?RT.b?.height:v?v.n:cn-1,now=real?last:cn;
 if(last==null)return;g.save();g.translate(UX,UY);g.scale(UK,UK);
 for(let n=last-99;n<=last;n++){const[x,y]=cbXY(n),left=Math.max(0,Math.min(100,100-(now-n)));
  F(x,y,6,18,left?mix('#c8912e','#6e2a22',left/100):'#2f9e62');F(x,y,1.3,18,'rgba(255,240,190,.55)');F(x+4.9,y,1.1,18,'rgba(0,0,0,.35)');F(x,y+2,6,.8,'#ffe9a0');
  if(left){F(x+1.8,y+4.6,.7,2.6,'#e7edf5');F(x+3.6,y+4.6,.7,2.6,'#e7edf5');F(x+1.8,y+4.6,2.5,.7,'#e7edf5');F(x+1.2,y+7,3.7,3.2,'#ffd86a');F(x+2.7,y+7.8,.7,1.5,'#3a2a08')}else txt('✓',x+3,y+10,'#fff',6);
  F(x+.2,y+12.4,5.6,5,'#14100a');if(cam.z>2.2)txt(String(left),x+3,y+16.3,left<11?'#9affc8':'#ffd0a0',3.3)}
 const a=t-UT.at;if(v&&v.n===UT.n&&a>1.6&&a<3.4){const[x,y]=cbXY(v.n);g.globalAlpha=Math.min(1,3.4-a);ell(x+3,y+9,13,17,'rgba(255,225,120,.35)');
  g.strokeStyle='#fff0a0';g.lineWidth=1.4;g.strokeRect(x-1,y-1,8,20);g.beginPath();g.moveTo(CX,270);g.quadraticCurveTo(CX,235,x+3,y+19);g.stroke();g.globalAlpha=1}
 g.restore()}
const RX=[174,210,246];
function along(pts,k){const L=pts.slice(1).map((q,i)=>Math.hypot(q[0]-pts[i][0],q[1]-pts[i][1]));let d=cl(k,0,1)*L.reduce((a,v)=>a+v,0),i=0;
 while(i<L.length-1&&d>L[i])d-=L[i++];const u=L[i]?d/L[i]:0;return[pts[i][0]+(pts[i+1][0]-pts[i][0])*u,pts[i][1]+(pts[i+1][1]-pts[i][1])*u]}
// ---------- sala de máquinas de vapor: calderas, chimeneas y grupo electrógeno (solo dibujo)
const BRASS='#d9a441',RIVET='#c9d3e0';
const svLine=(x1,y1,x2,y2,w,c)=>{g.strokeStyle=c;g.lineWidth=w;g.beginPath();g.moveTo(x1,y1);g.lineTo(x2,y2);g.stroke()};
const svGrad=(x0,x1,...c)=>{const q=g.createLinearGradient(x0,0,x1,0);c.forEach((v,i)=>q.addColorStop(i/(c.length-1),v));return q};
function svWheel(x,y,r,a,c){g.strokeStyle=c;g.lineWidth=1.6;g.beginPath();g.arc(x,y,r,0,7);g.stroke();
 for(let k=0;k<4;k++){const q=a+k*1.571;svLine(x,y,x+Math.cos(q)*r,y+Math.sin(q)*r,.9,c)}disc(x,y,1,'#e7edf5')}
function svGauge(x,y,r,q){disc(x,y,r+1,'#8a6a24');disc(x,y,r,BRASS);disc(x,y,r-1.5,'#f7f3e6');
 for(let k=0;k<7;k++){const a=Math.PI*(.8+k*.23);F(x+Math.cos(a)*(r-2.6)-.4,y+Math.sin(a)*(r-2.6)-.4,.8,.8,k>4?'#c33':'#333')}
 svLine(x,y,x+Math.cos(q)*(r-2),y+Math.sin(q)*(r-2),.9,'#c33');disc(x,y,1,'#2b303c')}
function stokehold(){ // mamparo remachado, cuadernas, lámparas, telégrafo, carboneras y suelo de chapa
 const fk=.5+.5*Math.sin(t*7);
 R(286,248,428,142,'#46506a');R(294,252,412,130,'#151015');
 for(let r=0;r<4;r++){const y=252+r*32.5;for(let x=294-(r%2)*30;x<706;x+=60){const a=Math.max(294,x),b=Math.min(706,x+60);if(b-a<2)continue;
   F(a,y,b-a,32.5,hs(r*17+x)>.5?'#251c20':'#1f181d');F(a,y,b-a,.8,'#3f3032');F(a,y,.8,32.5,'#0c090d');
   for(let k=a+4;k<b-2;k+=9)F(k,y+2.5,1.2,1.2,'#5c4a47');for(let k=y+10;k<y+30;k+=8)F(a+2.5,k,1.2,1.2,'#5c4a47')}}
 for(const x of[297,428,548,697]){blob([[x+5,256],[x+17,256],[x+5,270]],'#2e252d');F(x,252,5,128,'#2e252d');F(x,252,1.2,128,'#57443f');F(x+4,252,1,128,'#0c090d');
  for(let y=264;y<378;y+=11)F(x+2,y,1.3,1.3,'#8a7268')}
 F(294,252,412,5,'#362d35');F(294,256.4,412,.7,'#0a070b');for(let x=298;x<704;x+=12)F(x,253.8,1.4,1.4,'#8a7268');
 const q=g.createLinearGradient(0,380,0,296);q.addColorStop(0,'rgba(255,105,25,'+(.17+.04*fk).toFixed(3)+')');q.addColorStop(1,'rgba(255,105,25,0)');
 g.fillStyle=q;g.fillRect(294,296,412,84);
 // faroles de barco enrejados
 for(const x of[410,530]){const a=.07+.015*Math.sin(t*9+x);disc(x,272,20,'rgba(255,200,110,'+(a*.6).toFixed(3)+')');disc(x,272,11,'rgba(255,215,140,'+a.toFixed(3)+')');
  F(x-.5,257,1,9,'#8d97a6');F(x-4,266,8,2.5,'#b8862e');F(x-3,268.5,6,7,'#ffd479');F(x-1.2,269.5,2.4,5,'#fff6d0');
  for(const d of[-3.4,-.4,2.6])F(x+d,268.5,.8,7,'#3a2a12');F(x-3.6,275.5,7.2,1.5,'#b8862e')}
 // telégrafo de máquinas: la palanca pasa a TODA mientras se mina
 const full=cp>=T_MINE&&cp<T_FOUND,ta=full?-.35:-1.05,tx=317+Math.cos(ta)*12,ty=282+Math.sin(ta)*12;
 F(314,292,6,22,'#8a6a24');F(315,292,1.5,22,'#ffe9a0');F(309,313,16,3,'#b8862e');
 disc(317,282,13,'#8a6a24');disc(317,282,12,BRASS);disc(317,282,10,'#f3eedc');
 for(let k=0;k<5;k++){const a=Math.PI*(1+k/4);F(317+Math.cos(a)*7.6-1,282+Math.sin(a)*7.6-1,2,2,k===4?'#1f8a4c':k<2?'#c33':'#5a4a30')}
 svLine(317,282,tx,ty,2,'#3a2a12');disc(tx,ty,2,'#c0392b');disc(317,282,2,'#ffe9a0');
 F(306,286,22,7,'#14100a');txt(full?'TODA':'MEDIA',317,291.4,'#ffd86a',4.8);txt('TELÉGRAFO',317,266,'#c9a86a',4);
 // carboneras: cada una alimenta su montón
 BX.forEach((bx,i)=>{const x=bx-73;
  blob([[x,324],[x+24,324],[x+24,344],[x+17,354],[x+7,354],[x,344]],'#3a4152');F(x,324,24,2,'#8d97a6');F(x+1,326,2,17,'#596275');
  F(x+5,333,14,13,'#14100f');for(let k=0;k<9;k++)F(x+6+(k%3)*4+hs(k+i)*1.5,335+(k/3|0)*3.6,3,2.8,k%2?'#2c2e3a':'#07070a');
  F(x+4,330.5,16,2,'#b8862e');for(const d of[2,20.5]){F(x+d,327,1.3,1.3,RIVET);F(x+d,340,1.3,1.3,RIVET)}
  for(let k=0;k<2;k++){const v=(t*.8+k*.5+i*.3)%1;F(x+10.5+k*2,354+v*20,1.8,1.8,'rgba(8,8,12,'+(1-v).toFixed(2)+')')}});
 // suelo de chapa estriada
 R(290,380,420,8,'#2a2f3a');F(290,380,420,1,'#8d97a6');for(let x=294;x<704;x+=7){F(x,382.5,3,1.1,'#5d6880');F(x+3.5,385.3,3,1.1,'#474f61')}
 BX.forEach(bx=>F(bx-30,380,44,1,'rgba(255,160,70,'+(.35+.15*fk).toFixed(2)+')'))}
// caldera marina (tipo escocesa) vista de frente
function boiler(bx,i,fl,on,open){const hot=ST[i].fl>0,mine=cp>=T_MINE&&cp<T_FOUND;
 // humero: lleva los gases a la chimenea
 blob([[bx-16,288],[bx-8,240],[bx+14,240],[bx+17,288]],'#2b313e');blob([[bx-12,286],[bx-6,240],[bx-2,240],[bx-6,286]],'#4b556a');
 for(const y of[250,266]){F(bx-12,y,26,1.6,'#161a23');for(let x=-9;x<13;x+=5)F(bx+x,y-1.6,1.2,1.2,RIVET)}
 for(const d of[-30,18]){F(bx+d,371,12,9,'#39414f');F(bx+d,378,12,2,'#596275')}
 // virola
 g.beginPath();g.moveTo(bx-36,364);g.lineTo(bx-36,316);g.arc(bx,316,36,Math.PI,0);g.lineTo(bx+36,364);g.arcTo(bx+36,376,bx+24,376,12);
 g.lineTo(bx-24,376);g.arcTo(bx-36,376,bx-36,364,12);g.closePath();
 g.fillStyle=svGrad(bx-36,bx+36,'#242a37','#6b768c','#4a5468','#353d4e','#1a1e29');g.fill();g.strokeStyle='#0b0d13';g.lineWidth=1.8;g.stroke();
 g.strokeStyle='#b8862e';g.lineWidth=1.8;g.beginPath();g.moveTo(bx-30.5,368);g.lineTo(bx-30.5,316);g.arc(bx,316,30.5,Math.PI,0);g.lineTo(bx+30.5,368);g.stroke();
 for(let k=0;k<=16;k++){const a=Math.PI*(1+k/16);F(bx+Math.cos(a)*33.6-.7,316+Math.sin(a)*33.6-.7,1.4,1.4,RIVET)}
 for(let y=324;y<=364;y+=8)for(const d of[-33.6,33.6])F(bx+d-.7,y,1.4,1.4,RIVET);
 // puertas de la caja de humos, con bisagras y cierres
 blob([[bx-22,321],[bx-22,301],[bx-14,291],[bx+14,291],[bx+22,301],[bx+22,321]],'#0f1218');
 blob([[bx-20.5,319.5],[bx-20.5,301.5],[bx-13.5,292.5],[bx-.8,292.5],[bx-.8,319.5]],'#3a4254');
 blob([[bx+20.5,319.5],[bx+20.5,301.5],[bx+13.5,292.5],[bx+.8,292.5],[bx+.8,319.5]],'#2c3341');
 for(const y of[300,312]){F(bx-20.5,y,9,2,BRASS);F(bx+11.5,y,9,2,BRASS);disc(bx-20,y+1,1,'#8a6a24');disc(bx+20,y+1,1,'#8a6a24')}
 for(const d of[-5,5]){F(bx+d-.6,301,1.2,9,RIVET);disc(bx+d,306,2,BRASS)}
 if(mine||hot)F(bx-.8,294,1.6,24,'rgba(255,130,40,'+(.35+.4*fl).toFixed(2)+')');
 // válvula de seguridad de palanca: descarga cuando entra carbón
 F(bx-26,279,5,13,'#b8862e');F(bx-26,279,1.5,13,'#ffe9a0');F(bx-28,277,9,2.5,BRASS);svLine(bx-28,276,bx-14,272,1.4,RIVET);disc(bx-14,274,3,'#2b303c');
 if(hot)for(let k=0;k<4;k++){const v=(t*2.2+k*.25)%1;disc(bx-24-v*7,273-v*15,Math.round(1+v*3),'rgba(235,242,255,'+(.45*(1-v)).toFixed(2)+')')}
 // volante, placa y manómetro
 svWheel(bx-22,333,6.5,on?t*2:0,'#e8613a');
 F(bx-11,328,19,10,'#8a6a24');F(bx-10,329,17,8,'#14100a');txt('Nº '+(i+1),bx-1.5,335.2,'#ffd86a',5.5);
 svGauge(bx+20,333,8.5,Math.PI*(.8+(on?.75+.4*cl(flux,0,1)+.08*fl:.25)));
 // hogar de carga (el fogonero palea aquí)
 blob([[bx-31,376],[bx-31,353],[bx-26,346],[bx-14,346],[bx-9,353],[bx-9,376]],'#b8862e');
 blob([[bx-29,374],[bx-29,354],[bx-25,348],[bx-15,348],[bx-11,354],[bx-11,374]],'#2a1206');
 for(let k=0;k<7;k++){const h=6+9*(.5+.5*Math.sin(t*(11+k)+k*2+bx));F(bx-27+k*2,373-h,2,h,k%2?'#ff7a1a':'#ff4d10');F(bx-26.5+k*2,373-h*.55,1,h*.55,'#ffd23f')}
 if(hot)disc(bx-20,367,4,'#fff3b0');for(let k=0;k<6;k++)F(bx-27+k*2.5,370,1,3,'#15161c');
 if(open){F(bx-11,350,4.5,24,'#6b768a');F(bx-11,350,1,24,RIVET);disc(bx-20,362,17,'rgba(255,140,40,.16)')}
 else{F(bx-28,354,16,8,'#39414f');F(bx-25,350,10,4,'#39414f');F(bx-28,365,16,3,'#39414f');F(bx-28,371,16,2,'#39414f');
  F(bx-28,355,16,1.6,'#5d6880');F(bx-28,366,16,1.2,'#5d6880');F(bx-15,357,2,4,BRASS)}
 // segundo hogar, cerrado, con mirillas
 blob([[bx-6,376],[bx-6,354],[bx-2,348],[bx+6,348],[bx+10,354],[bx+10,376]],'#b8862e');
 blob([[bx-4.5,374],[bx-4.5,355],[bx-1.5,350],[bx+5.5,350],[bx+8.5,355],[bx+8.5,374]],'#39414f');
 F(bx-4.5,356,13,1.8,'#5d6880');F(bx-4.5,369,13,1.8,'#5d6880');
 for(let k=0;k<3;k++)F(bx-2+k*3.4,360,1.8,7,'rgba(255,'+(110+k*25)+',30,'+(.45+.5*Math.sin(t*(8+k*2)+bx+k)**2).toFixed(2)+')');
 F(bx+6,352,2,3,BRASS);
 // nivel de agua y grifo de purga
 F(bx+14,348,4,22,BRASS);F(bx+15,349,2,20,'#0a1018');{const w=on?Math.sin(t*3+i):0;F(bx+15,358+w,2,11-w,'#3f9cff')}
 F(bx+12.5,346.5,7,2.5,RIVET);F(bx+12.5,369.5,7,2.5,RIVET);F(bx+20,345,7,2.5,'#b8862e');F(bx+22.5,342,2,3,BRASS);
 // cenicero
 F(bx-26,376,38,4,'#140a07');for(let k=0;k<6;k++)F(bx-23+k*6,377.5,2.5,1.5,'rgba(255,120,30,'+(.3+.6*hs(k+i*7+Math.floor(t*6))).toFixed(2)+')')}
function funnels(){ // chimeneas inclinadas a popa, con vientos, tubo de escape, silbato y mangueras
 const off=y=>(y-146)*.07,hw=y=>11+(y-146)*.028;
 for(const x of[430,550]){g.fillStyle=svGrad(x-4,x+6,'#8d97a6','#eef3f9','#aab4c0','#66718a');g.beginPath();g.moveTo(x-4,236);g.lineTo(x-4,214);
  g.quadraticCurveTo(x-4,203,x+6,203);g.lineTo(x+6,219);g.quadraticCurveTo(x+4,219,x+4,223);g.lineTo(x+4,236);g.closePath();g.fill();
  ell(x+6,211,3.4,8.6,'#e7e2d6');ell(x+6.4,211,2.3,6.8,'#8e241d');F(x-5.5,231,11,3,'#46506a');F(x-5.5,231,11,.8,RIVET)}
 BX.forEach((bx,i)=>{const hot=ST[i].fl>0,
  seg=(y0,y1,c,e=0)=>blob([[bx+off(y0)-hw(y0)-e,y0],[bx+off(y0)+hw(y0)+e,y0],[bx+off(y1)+hw(y1)+e,y1],[bx+off(y1)-hw(y1)-e,y1]],c),
  red=svGrad(bx-11,bx+18,'#73241a','#db5c40','#bd4330','#8a2c1e','#4c150f'),dark=svGrad(bx-11,bx+18,'#1a1d26','#565d72','#2b303e','#181b24','#0b0d12');
  for(const[d,x]of[[-1,bx-31],[-1,bx-21],[1,bx+31],[1,bx+40]])svLine(bx+off(170)+d*hw(170),170,x,234,.6,'rgba(190,205,230,.45)');
  seg(148,166,dark);seg(166,228,red);seg(166,169.5,'#efe6d0',.3);
  for(let y=173;y<226;y+=5){F(bx+off(y)-hw(y)*.45,y,.9,.9,'rgba(255,225,200,.5)');F(bx+off(y)+hw(y)*.5,y,.9,.9,'rgba(0,0,0,.5)')}
  for(const y of[183,205]){seg(y,y+2.6,dark,.8);for(let k=-2;k<=2;k++)F(bx+off(y)+k*hw(y)*.42-.5,y+.8,1,1,'#aab4c0')}
  if(i===1){const x=bx+off(195);disc(x,195,8,'#8a6a24');disc(x,195,7,'#f3eedc');txt('₿',x,198.8,'#e8761a',10.5)}
  const px=y=>bx+off(y)+hw(y)+2.6;
  svLine(px(230),230,px(141),141,2.2,'#8a6a24');svLine(px(230)-.5,230,px(141)-.5,141,.7,'#ffe9a0');F(px(141)-2.2,139,4.4,2.6,BRASS);
  for(const y of[176,215])F(px(y)-4,y,5.4,1.6,'#46506a');
  F(bx-10,144,20,2.5,'#0b0d12');F(bx-13,146,26,4.5,'#2f3543');F(bx-13,146,26,1,'#aab4c0');F(bx-13,149.8,26,1,BRASS);
  for(let x=-11;x<12;x+=4.4)F(bx+x,147.8,1,1,RIVET);
  F(bx-9,144.6,18,1.6,hot?'#ffb347':'#4a2f26');if(hot)disc(bx,143,7,'rgba(255,140,40,.22)');
  const c=bx+off(230);F(c-17,227,34,9,'#3d4558');F(c-18,225.5,36,2,'#aab4c0');for(let k=0;k<7;k++)F(c-13+k*4,229.5,2,4.5,'#161a24');
  F(c-18,234,36,2.4,'#2b303c');for(const x of[-16,14.5])F(c+x,230,1.5,1.5,'#e7edf5')});
 // silbato de vapor de la chimenea central (de aquí sale el chorro al hallar el bloque)
 F(503,197.5,6,1.8,'#8a6a24');F(502,195,2.4,4,'#8a6a24');F(500.5,186,5.5,9,BRASS);F(501.2,186,1.4,9,'#ffe9a0');F(500,184,6.5,2.4,'#ffe9a0');F(500.5,190,5.5,1,'#8a6a24');
 if(cp>=T_FOUND&&cp<T_FOUND+.8)disc(503,183,5,'rgba(255,255,255,.35)')}
function steamPlant(mining){ // colector de vapor → motor vertical de biela → dinamo → cuadro eléctrico
 const rot=t*(mining?14:6),pipeV=(x,y,h)=>{F(x,y,5,h,'#8d97a6');F(x,y,1.4,h,'#e7edf5');F(x+3.6,y,1.4,h,'#515a6b')},flange=(x,y,w,h)=>{F(x,y,w,h,RIVET);F(x,y+h-.8,w,.8,'#515a6b')};
 F(394,255,271,6,'#8d97a6');F(394,255,271,1.4,'#e7edf5');F(394,259.4,271,1.6,'#515a6b');
 for(const x of[404,452,478,566,590,648])flange(x,253.5,2.8,9);
 BX.forEach(bx=>{const x=bx+22;pipeV(x,260,31);flange(x-2,261,9,2.6);flange(x-2.5,288,10,3);svWheel(x+2.5,274,5,mining?t*1.5:.4,'#d9473a')});
 for(let k=0;k<8;k++){const u=394+wr(t*45+k*37,269);R(u-1.5,256.5,3,3,'rgba(255,255,255,.85)')}
 pipeV(661,256,54);flange(659,253.5,9,9);flange(659,268,9,2.8);flange(659,296,9,2.8);svWheel(663.5,283,6.5,mining?t*1.5:.4,'#d9473a');
 txt('GENERADOR',682.5,303,'#ffd479',5.4);
 // bancada y bastidor del motor
 F(640,376,72,4,'#596275');F(640,376,72,1,'#aab4c0');for(const x of[642,677,708])F(x,377.5,1.6,1.6,'#e7edf5');
 for(const d of[-1,1]){svLine(663+d*10,332,663+d*16,376,3.2,'#4a5366');svLine(663+d*10-.8,332,663+d*16-.8,376,1,'#8d97a6')}
 // volante
 disc(663,362,14,'#14161f');disc(663,362,13,'#8d97a6');disc(663,362,10,'#141821');
 for(let k=0;k<5;k++){const q=rot+k*1.2566;svLine(663,362,663+Math.cos(q)*11,362+Math.sin(q)*11,1.8,'#d9e2ec')}
 // correa y dinamo
 g.setLineDash([3.5,2.5]);g.lineDashOffset=-wr(rot*7,6);svLine(663,348.8,695,360.8,1.8,'#9a6a3c');svLine(695,372.2,663,375.2,1.8,'#9a6a3c');g.setLineDash([]);g.lineDashOffset=0;
 F(682,356,28,20,'#3d4555');F(682,356,28,2,'#8d97a6');
 for(let k=0;k<4;k++){const x=684+k*6.6;F(x,359,4.4,15,'#a8581f');F(x+.8,359,1,15,'#f0a35a');for(let y=361;y<373;y+=3)F(x,y,4.4,.6,'#6b3410')}
 disc(695,366,6,'#14161f');disc(695,366,5,'#b8862e');for(let k=0;k<3;k++){const q=rot*2.3+k*2.094;svLine(695,366,695+Math.cos(q)*4.6,366+Math.sin(q)*4.6,1,'#fff0b0')}disc(695,366,1.5,'#2b303c');
 F(709,361,3,10,'#b8862e');if(mining)F(710+hs(Math.floor(t*22))*2.5,361+hs(Math.floor(t*17)+3)*9,1.6,1.6,'#bff3ff');
 // cruceta, biela y manivela
 const px=663+Math.cos(rot)*7,py=362+Math.sin(rot)*7,hy=py-Math.sqrt(400-(px-663)**2);
 F(661.8,332,2.4,hy-332,'#e7edf5');
 svLine(663,362,px,py,3.6,'#c9362c');svLine(663,hy,px,py,2.2,'#e7edf5');F(658,hy-2.4,10,4.8,BRASS);F(658,hy-2.4,10,1,'#ffe9a0');
 disc(px,py,2,BRASS);disc(663,362,3,'#ffd23f');
 // cilindro y caja de distribución
 F(651,311,25,20,'#3a4254');F(654.5,311,5,20,'#7b879b');F(669,311,7,20,'#252b38');
 for(const y of[308,329]){F(649,y,29,3.6,BRASS);F(649,y,29,1,'#ffe9a0');for(let x=651;x<677;x+=6)F(x,y+1.6,1.2,1.2,'#4a3410')}
 F(644,313,7,14,'#2e3544');F(644,313,7,1.5,'#aab4c0');F(645,341,2.6,2.6,Math.sin(t*6)>0?'#6dffb0':'#2f8a62');
 if(mining)for(let k=0;k<3;k++){const v=(t*1.8+k/3)%1;disc(643-v*6,324-v*13,Math.round(1+v*2.5),'rgba(235,242,255,'+(.4*(1-v)).toFixed(2)+')')}
 // cuadro de mármol: voltímetro, interruptor de cuchilla y bombilla
 F(682,328,28,24,'#8a6a24');F(683.5,329.5,25,21,'#d9d3c4');svLine(684,346,697,330,.5,'#aaa395');svLine(694,350,708,338,.5,'#aaa395');
 svGauge(692,340,7,Math.PI*(1.15+(mining?.6:.3)+.04*Math.sin(t*13)));
 {const a=mining?-1.571:-.85,x=703.5+Math.cos(a)*11,y=347+Math.sin(a)*11;disc(703,336,1,'#8a6a24');svLine(703.5,347,x,y,1.8,'#b8762e');disc(x,y,2,'#14161f');disc(703,347,1,'#8a6a24')}
 for(const x of[689,701])F(x,352,1.4,4,BRASS);
 if(mining)disc(688,319,9,'rgba(255,214,120,'+(.2+.06*Math.sin(t*20)).toFixed(3)+')');
 F(686.5,323,3.4,5,'#8a6a24');disc(688,319,4,mining?'#ffe9a0':'#5b6478');F(687,317,1.2,2.4,mining?'#fff':'#aab4c0');
 if(mining)for(let k=0;k<7;k++)F(697+hs(k+Math.floor(t*18))*9,323+k*1.6,1.3,1.3,'#bff3ff')}
function energy(p,winB){const mining=p>=T_MINE&&p<T_FOUND,won=p>=T_FOUND&&p<T_DROP,dot=(q,c,z)=>R(q[0]-z/2,q[1]-z/2,z,z,c),
  way=i=>[[RX[i]+16,276],[RX[i]+16,266],[228,266],[228,244],[650,244],[650,100],[657,100]];
 // sala acorazada de popa (x 170..283: a salvo del casco, de trail() y de cartX())
 R(170,258,113,128,'#6f7a88');R(173,261,107,122,'#0a1220');for(let x=176;x<278;x+=13)F(x,262,.6,112,'#1b2a44');
 F(173,261,107,122,'rgba(60,140,255,.07)');R(283,262,3,120,'#46506a');
 for(let x=175;x<280;x+=10){F(x,259,1.4,1.4,'#e7edf5');F(x,384,1.4,1.4,'#e7edf5')}
 F(201,389,52,11,'#b8862e');F(202,390,50,9,'#0a1018');txt('SALA ASIC',227,397,'#9fc8e6',6.5);
 F(173,375,107,8,'#1d2634');for(let x=175;x<278;x+=5)F(x,377,2.5,4,'#33415a');
 // calderas → vapor → generador eléctrico → bus → sala ASIC
 steamPlant(mining);
 const bus=[[700,334],[700,249],[292,249],[292,277],[178,277]];
 for(const[w,c]of[[4,'#3d2a10'],[2,'#d9a441']])bus.slice(1).forEach((q,i)=>{const o=bus[i];F(Math.min(o[0],q[0])-w/2,Math.min(o[1],q[1])-w/2,Math.abs(q[0]-o[0])+w,Math.abs(q[1]-o[1])+w,c)});
 for(let x=320;x<690;x+=46){F(x,246,3,6,'#efe6d0');F(x-.5,248,4,.7,'#8d97a6')}
 for(let k=0;k<12;k++)dot(along(bus,wr(t*(mining?.22:.09)+k/12,1)),'#fff6b0',3);
 txt('CARBÓN → VAPOR → ELECTRICIDAD',490,396,'#ffc857',8);
 // canal de hashes/nonces: sala ASIC → comparador TARGET
 R(227,244,3,23,'#2f6f7a');R(227,243,422,2,'#2f6f7a');R(649,99,2,146,'#2f6f7a');R(649,99,6,2,'#2f6f7a');R(190,265,75,2,'#2f6f7a');
 txt('NONCES → TARGET',455,241,'#7fe9ff',6);
 RX.forEach((x,i)=>{const w=won&&i===winB;
  F(x-2,276,36,99,w?'#3dff8a':'#3a4866');F(x,278,32,95,'#141b29');F(x,278,2,95,'#2b3650');F(x+2,278.5,28,1.6,COLS[i]);
  disc(x+16,285,6,'#05080f');for(let k=0;k<3;k++){const q=t*(mining?22:3)+k*2.094+i;for(let v=1;v<5.5;v+=.7)F(x+16+Math.cos(q+v*.12)*v,285+Math.sin(q+v*.12)*v,1.3,1.3,'#8fa2bc')}F(x+15,284,2,2,'#e7edf5');
  for(let k=0;k<11;k++){const y=293+k*7.4;F(x+2,y,28,6,'#222e45');F(x+2,y,28,.7,'#4a5c80');for(let j=0;j<4;j++)F(x+20+j*2.4,y+1.5,1,3.2,'#05080f');
   for(let l=0;l<6;l++)F(x+4+l*2.5,y+2.2,1.5,1.5,w?'#3dff8a':mining&&hs(Math.floor(t*9)+i*7+k*3+l*11)>.5?(l%3?'#6dffb0':'#ffd23f'):'#35506a')}
  F(x+7,373,1.2,4,'#d9a441');F(x+24,373,1.2,4,'#2f6f7a');
  if(mining)for(let j=0;j<3;j++){const v=(t*.8+j/3+i*.2)%1;F(x+6+j*9+Math.sin(t*3+j)*2,276-v*9,1.4,2,'rgba(255,140,60,'+(.6*(1-v)).toFixed(2)+')')}
  if(w){F(x+2,328,28,10,'#06281a');txt('NONCE ✓',x+16,335,'#9affc8',5.5)}
  dot([x+16,278],'#ffd479',3);
  if(mining)for(let j=0;j<2;j++){const k=(t*.9+i*.31+j*.5)%1;
   if(k<.75)dot(along(way(i),k/.75),'#ffe9a0',3);else dot(along(way(i),1-(k-.75)*.8),'#ff5a4e',3)}});
 if(p>=T_FOUND-.4&&p<T_FOUND+.2){const k=cl((p-T_FOUND+.4)/.4,0,1),q=along([...way(winB),[705,171]],k);dot(q,'rgba(120,255,180,.35)',11);dot(q,'#eafff2',5)}
 targetScreen(p);g.save();g.translate(0,50);door();g.restore();hrScreen()}
// reparación: cada 30 s el primer fogonero va a la sala ASIC (4 s ida, 6 s arreglo, 4 s vuelta)
function fixT(){const u=(fxT+22)%30;return u<14?u:-1}
let fxT=0; // reloj propio: no salta al cambiar de modo ni al llegar un bloque real
const fixX=u=>328-90*(u<4?u/4:u<10?1:(14-u)/4);
function door(){const u=fixT(),o=u<0?0:cl((34-Math.abs(fixX(u)-288))/14,0,1),h=34-Math.round(o*30);
 R(279,292,19,39,'#b8862e');R(282,296,13,34,'#05080f');
 fixer();
 R(282,296,13,h,'#8d97a6');R(282,296,2,h,'#c9d3e0');R(282,296+h-2,13,2,'#46506a');
 if(o<.1){R(286,311,5,5,'#d9a441');R(288,313,1,1,'#46506a')}
 R(286,293,5,2,o>.5?'#3dff8a':'#ff5a4e')}
function fixer(){const u=fixT();if(u<0)return;
 const fix=u>=4&&u<10,x=fixX(u),hit=fix&&Math.sin(t*9)>0,bx=fix?x+9:x+(u<4?5:-17);
 man(x,330,COLS[0],u<10?-1:1,{i:0,w:!fix,up:hit});
 const by=fix?323:318;R(bx,by,13,7,'#c9362c');R(bx,by+2,13,1,'#7d1f19');R(bx+3,by-3,7,1,'#cfd8e3');R(bx+3,by-3,1,3,'#cfd8e3');R(bx+9,by-3,1,3,'#cfd8e3');
 if(!fix)return;
 const hx_=x-13,hy=hit?303:312;
 if(u<7){R(hx_,hy,2,11,'#cfd8e3');R(hx_-2,hy-3,2,4,'#cfd8e3');R(hx_+2,hy-3,2,4,'#cfd8e3')} // llave inglesa
 else{R(hx_,hy,2,11,'#a8703a');R(hx_-3,hy-3,8,4,'#8d97a6')} // martillo
 if(hit)for(let j=0;j<5;j++)R(hx_-6+hs(j+Math.floor(t*18))*12,305+hs(j*3+Math.floor(t*18))*10,2,2,'#ffe27a');
 txt('REPARANDO',x,294,'#ffe27a',7)}
function targetScreen(p){const real=(dataMode!=='sim'&&!RP),ok=p>=T_FOUND&&p<T_DROP,mine=p>=T_MINE&&p<T_FOUND,
  h=ok?blockHash(cn):mine?badHash(Math.floor(t*14)):'------',col=ok?'#9affc8':mine?'#ff6a5c':'#35606a';
 R(652,62,106,66,'#6f7a88');R(655,65,100,61,ok?'#06281a':'#03130c');R(655,65,100,2,ok?'#3dff8a':'#ffb83a');R(655,124,100,2,ok?'#3dff8a':'#ffb83a');
 for(const x of[653,755])for(const y of[63,124])R(x,y,2,2,'#e7edf5');
 txt('TARGET  < 0000…',705,75,'#ffb83a',8);
 if(real){txt(RT.b?'ÚLTIMO BLOQUE #'+RT.b.height:'SIN DATOS',705,95,'#9affc8',8);if(RT.b)txt('…'+RT.b.id.slice(-16),705,111,'#cfe8ff',7);return}
 hexText(h,669,80,3,col);
 for(let k=0;k<4;k++){const z=h[k]==='0';R(669+k*12,98,9,3,h[0]==='-'?'#26404a':z?'#3dff8a':'#ff5a4e')}
 txt(ok?'✓ HASH VÁLIDO':mine?'✗ NO CUMPLE':'ESPERANDO PLANTILLA',705,111,col,8);
 txt(mine?'NONCE '+hexRnd(Math.floor(t*6)+31,8):ok?'SELLANDO BLOQUE #'+blockNum():'',705,120,'#cfe8ff',6);
 if(mine)R(656,68+(t*40)%54,98,1,'rgba(120,235,255,.25)')}
function hullPath(){g.beginPath();g.moveTo(76,236);g.lineTo(1030,238);g.quadraticCurveTo(1070,236,1114,224);
 g.bezierCurveTo(1100,252,1086,282,1084,320);g.bezierCurveTo(1086,350,1108,362,1106,378);g.quadraticCurveTo(1100,404,1052,406);
 g.lineTo(214,406);g.bezierCurveTo(170,405,160,388,156,362);g.bezierCurveTo(148,326,88,320,78,264);g.closePath()}
function hull(){g.save();hullPath();g.fillStyle='#2b3445';g.fill();g.clip();
 F(60,236,1070,10,'#7a3a22');F(60,236,1070,1.5,'#c8915a');F(60,246,1070,2,'#d9a441');
 F(60,248,1070,16,'#343e52');F(60,282,1070,14,'#222a39');
 F(60,296,1070,5,'#e9e3d0');F(60,301,1070,110,'#963038');F(60,338,1070,34,'#7f262f');F(60,372,1070,38,'#641c25');
 g.lineWidth=1;g.strokeStyle='rgba(8,12,20,.55)';
 for(const y of[264,282,318,350,380]){g.beginPath();g.moveTo(60,y-3);g.quadraticCurveTo(590,y+5,1130,y-7);g.stroke()}
 for(let x=104;x<1100;x+=46){F(x,248,1,48,'rgba(8,12,20,.35)');for(let y=252;y<294;y+=7)F(x+3,y,1.5,1.5,'#7b879b')}
  detHull();
  g.restore();
  hullPath();g.lineWidth=3;g.strokeStyle='#11151f';g.stroke();
 for(const x of[104,132,1000,1040]){disc(x,260,6,'#d9a441');disc(x,260,4,'#12324a');F(x-2,257,2,2,'#bfeaff')}
 disc(1064,256,6,'#11151f');F(1063,258,3,24,'#8d97a6');F(1057,263,15,2,'#8d97a6');
 for(let k=-11;k<=11;k++)F(1064+k,283-k*k/14,2,3,'#aab4c0');
 txt('BITCOIN',1056,294,'#ffd479',11);
 // timón bajo la bovedilla
 F(78,268,5,90,'#566174');F(64,350,22,42,'#641c25');F(64,350,4,42,'#963038');F(64,390,22,2,'#11151f');
 for(const x of[150,1088])for(let k=0;k<9;k++){const v=(t*1.3+k/9)%1;F(x+(x<500?-1:1)*v*22+k%3*3,298+Math.sin(t*5+k)*2,3,2,'rgba(230,245,255,'+(.85*(1-v)).toFixed(2)+')')}}
function ship(b){const p=cp,wp=CH[CH.length-1],q=qt(p),sq=p-T_FOUND+12.4;
 R(84,222,986,2,'#5b667a');for(let x=90;x<1065;x+=45)R(x,222,2,14,'#5b667a');
 hull();detDeck();
 R(100,372,190,4,'#5b667a');
 stokehold();
 BX.forEach((bx,i)=>{const fl=.5+.5*Math.sin(t*9+bx),a=actorState('s',i),u=a.anim==='idle'?0:(ST[i].ph||0)%1,on=a.anim==='work',open=on&&u>.4&&u<.85;
  disc(bx-20,362,30,'rgba(255,100,30,.07)');
  g.save();g.translate(0,50);R(bx-73,318,2,12,'#6b4a2e');for(let r=0;r<4;r++)for(let k=0;k<6-r;k++){const x=bx-70+r*1.6+k*3.2;F(x,327-r*3,3,3,(k+r)%3?'#15161c':'#2c2e3a');F(x+.5,327.5-r*3,.8,.8,'#6b6f80')}g.restore();
  boiler(bx,i,fl,on,open);
  g.save();g.translate(0,50);
  if(on)for(let k=0;k<4;k++){const v=(t*1.4+k*.25+i*.3)%1;F(bx+21+v*8,295-v*14,1.5+v*2,1.5+v*2,'rgba(255,255,255,'+(.45*(1-v)).toFixed(2)+')')}
  if(i||fixT()<0){man(bx-42,330,COLS[i],1,{b:on&&u<.25?3:0,i,up:a.anim==='win'});shovel(bx-42,330,u);}
  if(a.flash)F(bx-43,296,3,3,'#fff6b0');
  if(on&&ST[i].fl>0)for(let k=0;k<6;k++)F(bx-32+hs(k+i+Math.floor(t*20))*16,298+hs(k*7+Math.floor(t*20))*22,1.6,1.6,'#ffe9a0');g.restore()});
 R(78,236,1002,4,'#3a3f4d');for(let x=84;x<1086;x+=24)R(x,238,2,2,'#6f7a88');
 R(150,236,600,2,'#8a94a6');
 funnels();
 {const bl=Math.sin(t*3)>0?.9:.35;R(116,216,4,4,'rgba(255,60,60,'+bl+')');R(112,212,12,12,'rgba(255,60,60,'+bl*.12+')');R(1058,216,4,4,'rgba(60,255,110,'+bl+')');R(1054,212,12,12,'rgba(60,255,110,'+bl*.12+')');for(const x of[160,200,740,790,840,890,940]){R(x-4,282,8,8,'#d9a441');R(x-3,283,6,6,mix('#ffd479','#ff9a3a',(Math.sin(t+x)+1)/2))}}
 bridge(p);
 // torno de la cadena: rueda dentada, tambor, freno y motor
 const spin=wp.L?0:t*8;F(162,232,46,4,'#2b3140');
 g.strokeStyle='#8d97a6';g.lineWidth=3;g.beginPath();g.moveTo(170,233);g.lineTo(181,220);g.lineTo(193,233);g.stroke();
 for(let k=0;k<12;k++){const q=spin*.5+k*Math.PI/6;F(179.3+Math.cos(q)*13,218.3+Math.sin(q)*13,3.4,3.4,'#b8862e')}
 disc(181,220,12,'#d9a441');disc(181,220,9,'#3d2a1b');
 for(let k=0;k<12;k++){const q=spin+k*Math.PI/6;F(180+Math.cos(q)*7,219+Math.sin(q)*7,2,2,'#c9d3e0')}
 for(let k=0;k<6;k++){const q=spin*.5+k*Math.PI/3;for(let v=2;v<9;v++)F(180.3+Math.cos(q)*v,219.3+Math.sin(q)*v,1.5,1.5,'#ffd479')}
 disc(181,220,3,'#e7edf5');disc(181,220,1.2,'#14161f');
 F(196,221,11,11,'#46506a');F(196,221,11,2,'#aab4c0');F(200,225,3,3,wp.L?'#5a2a2a':Math.sin(t*14)>0?'#ff5a4e':'#ffb347');
 F(202,207,1.5,14,'#aab4c0');F(201,205,3.5,3.5,wp.L?'#ff5a4e':'#3dff8a');
 R(104,240,12,10,'#242a36');chainL(170,226,80,252,0,300);disc(80,252,7,'#d9a441');disc(80,252,5,'#10141d');for(let k=0;k<4;k++){const q=spin*.5+k*1.571;for(let v=1;v<5;v++)F(79.4+Math.cos(q)*v,251.4+Math.sin(q)*v,1.2,1.2,'#c9d3e0')}
 // propulsión
 const ps=Math.abs(Math.sin(t*16))*12;R(90,304,6,36,'#2a2f3a');R(94,322-ps,4,2*ps+4,'#b08a3a');R(96,319,4,10,'#6f7a88');
 // red de arrastre (no pasa de x=1143: la mempool empieza en 1144)
 const nf=cl(flux,0,1),sw=Math.sin(t*1.6)*2,bz=(a,b,c,u)=>(1-u)*(1-u)*a+2*(1-u)*u*b+u*u*c,
  net=()=>{g.beginPath();g.moveTo(1096,321);g.quadraticCurveTo(1112+sw,295,1136,298);g.quadraticCurveTo(1142,338,1136,376);g.quadraticCurveTo(1112-sw,378,1096,335);g.closePath()};
 g.strokeStyle='#8d97a6';g.lineCap='round';g.lineWidth=4;g.beginPath();g.moveTo(1074,235);g.lineTo(1126,264);g.stroke();
 g.lineWidth=1;g.strokeStyle='#e9d9a8';g.beginPath();g.moveTo(1112,306);g.lineTo(1126,264);g.lineTo(1136,298);g.stroke();disc(1126,264,3.5,'#d9a441');
 g.save();net();g.fillStyle='rgba(30,150,160,'+(.22+.25*nf)+')';g.fill();g.clip();
 g.strokeStyle=nf>.2?'#b6ffe0':'rgba(240,225,180,.8)';g.lineWidth=.7;g.beginPath();
 for(let k=-80;k<=80;k+=9){g.moveTo(1092,337+k-30+sw);g.lineTo(1144,337+k+30);g.moveTo(1092,337+k+30);g.lineTo(1144,337+k-30-sw)}g.stroke();g.restore();
 net();g.strokeStyle='#c9a86a';g.lineWidth=2;g.stroke();
 g.beginPath();g.ellipse(1136,337,4.5,39,0,0,7);g.strokeStyle='#ffd479';g.lineWidth=2.4;g.stroke();
 for(let i=1;i<6;i++){const u=i/6;disc(bz(1096,1112+sw,1136,u),bz(321,295,298,u),2.8,i%2?'#ff7a45':'#fff3d6');disc(bz(1096,1112-sw,1136,u),bz(335,378,376,u),1.8,'#6f7a88')}
 for(let k=0;k<9&&nf>0;k++){const u=(t*1.6+k/9)%1;F(1138-u*42,337+Math.sin(k*9)*32*(1-u),2,2,'rgba(234,255,242,'+nf.toFixed(2)+')')}
 // ===== LONJA: toldo, elevador, tolva de inspección, balanza y cofre de fees =====
 for(let i=0;i<28;i++){const c=i%2?'#c8463a':'#efe6d0';R(754+i*10,150,10,8,c);R(756+i*10,158,6,2,c)}
 R(754,148,280,2,'#6b4a2e');R(757,160,3,76,'#6b4a2e');R(1029,160,3,76,'#6b4a2e');
 R(840,136,116,12,'#3d2a1b');R(840,136,116,1,'#d9a441');txt('LONJA DE TRANSACCIONES',898,145,'#ffd479',6);
 for(const x of[856,924]){const sw=Math.round(Math.sin(t*1.6+x));R(x,160,1,6,'#6f7a88');R(x-6+sw,163,13,13,'rgba(255,212,121,.16)');R(x-2+sw,166,5,7,'#ffd479');R(x-3+sw,165,7,1,'#46506a');R(x-3+sw,173,7,1,'#46506a')}
 // elevador y cinta
 for(let v=0;v<PTL;v+=5){const a=pp(v);R(a[0]-5,a[1]-2,9,6,'#141821');R(a[0]-5,a[1]-2,9,2,((v+t*48)%15<7)?'#3a4152':'#5a6577')}
 for(let v=8;v<PTL;v+=20){const a=pp(v),r=t*8+v;R(a[0]-3,a[1]+4,5,5,'#8d97a6');R(a[0]-1+Math.cos(r)*1.6,a[1]+6+Math.sin(r)*1.6,1,1,'#14161f')}
 for(let k=0;k<5;k++){const a=pp((k*16+t*24)%PL[0]);R(a[0]-8,a[1],15,2,'#b8862e');R(a[0]-8,a[1]-3,2,3,'#b8862e')}
 MF.forEach(f=>{if(f.on){const a=pp(f.pr);drawCreature(a[0]-7,a[1]-7,f,1.05,true)}});
 // tolva con hielo; la tx en revisión sube a la pinza bajo el escáner
 const chk=checking();
 R(950,230,3,6,'#46506a');R(1007,230,3,6,'#46506a');
 for(let r=0;r<18;r++){const n=Math.floor(r/3);R(946+n,214+r,68-n*2,1,r%6<5?'#6b4a2e':'#3d2a1b')}
 R(946,212,68,3,'#aab4c0');for(let k=0;k<17;k++)R(949+k*4,215+k%3,3,2,k%4?'#bfe8ff':'#ffffff');
 SEL.map((v,n)=>[v,n]).filter(([v,n])=>v.f.aboard&&q<v.t0&&n!==chk).slice(0,20).forEach(([v],k)=>drawCreature(951+(k%5)*12,228-Math.floor(k/5)*7+Math.round(Math.sin(t*8+k*2)*.8),v.f,.95,true));
 R(949,231,62,5,'#5a3d24');for(let k=0;k<6;k++)R(953+k*11,233,1,1,'#d9a441');
 if(chk>=0){const sx=950+wr(t*90,58);R(948,206,64,18,'rgba(63,156,255,.16)');R(sx,206,2,18,'rgba(150,240,255,.85)');
  for(const x of[961,993]){R(x,206,2,9,'#aab4c0');R(x+(x<979?2:-3),213,3,2,'#aab4c0')}drawCreature(968,210,SEL[chk].f,1.25,true)}
// ---------- tres estaciones: plantilla · energía → ASIC → target → prensa · reporte caja
 const landed=SEL.filter(s=>q>=s.t0+.8),used=landed.reduce((a,s)=>a+s.f.vb,0),fees=((RP&&RT.rb.extras?.totalFees!=null?RT.rb.extras.totalFees:landed.reduce((a,s)=>a+s.f.vb*s.f.fee,0))/1e8).toFixed(4).replace('.',',');
 const lift=ez(cl((q-8.2)/.5,0,1)),mv=ez(cl((q-8.7)/.8,0,1)),down=ez(cl((q-9.5)/.4,0,1)),ox=-72*mv,oy=-22*lift+22*down;
 const dip=q<8.2&&landed.some(s=>q-s.t0-.8<.15)?1:0,tl=q<8.5?Math.round(cl(used/CAP*3,0,3)):0,yL=214+dip+Math.round(cl(used/CAP,0,1)*2),yR=214-tl,spot=i=>[765+(i%4)*6,yL-1-Math.floor(i/4)*4];
 // espacio del bloque: un tramo por tx, ancho = vB, color = sat/vB
 R(765,183,84,8,'#0a1018');{let x=766;landed.forEach(s=>{const w=s.f.vb/CAP*82;R(x,184,Math.max(1,w-1),6,bcol(s.f.fee));x+=w})}R(848,181,1,12,'#ff5a4e');
 txt('PLANTILLA vB · '+Math.round(used/CAP*100)+'% de '+CAP+' vB',806,181,'#cfe8ff',5);
 // balanza de plataforma: la aguja marca el espacio ocupado
 F(760,233,40,3,'#2b303c');F(764,230,32,3,'#596275');for(let k=0;k<5;k++)F(774+(k%2)*9,yL+3+k*(227-yL)/5,4,1.4,'#aab4c0');F(777,yL+2,2,228-yL,'#596275');
 F(761,yL,34,3,'#d9a441');F(761,yL,34,1,'#ffe9a0');F(796,220,14,2,'#8d97a6');
 disc(827,208,18,'#8a6a24');disc(827,208,17,'#d9a441');disc(827,208,15,'#f7f3e6');
 for(let k=0;k<=20;k++){const q_=Math.PI*(.8+k*.07),c=k>17?'#d0372c':k>13?'#d9a441':'#3f8b62';F(827+Math.cos(q_)*12.5-.8,208+Math.sin(q_)*12.5-.8,1.8,1.8,c)}
 {const a=Math.PI*(.8+1.4*cl(used/CAP,0,1))+(dip?.05*Math.sin(t*40):0);for(let v=0;v<11;v+=.6)F(827+Math.cos(a)*v-.6,208+Math.sin(a)*v-.6,1.2,1.2,'#b0332a')}disc(827,208,2,'#2b303c');
 hexText(String(used).padStart(4,'0'),819,214,1,'#20303f');txt(SEL.length&&landed.length>=SEL.length?'CABE':'vB',827,224,'#1f8a4c',4.5);
 // bote de comisiones: una ficha por tx
 F(810,227,36,9,'rgba(160,220,255,.16)');F(810,227,1,9,'#aab4c0');F(845,227,1,9,'#aab4c0');F(810,235,36,1.5,'#d9a441');txt('COMISIONES',828,244,'#ffd7a8',5.5);
 landed.forEach((s,i)=>{const k=cl((q-s.t0-.8)/.45,0,1),a=spot(i),x=813+(i%8)*4,y=232.5-Math.floor(i/8)%3*2.6;
  R(a[0]+(x-a[0])*k,a[1]+(y-a[1])*k-Math.sin(k*Math.PI)*12,3,2,bcol(s.f.fee))});
 SEL.forEach((s,i)=>{const sp=spot(i);if(q<s.t0||q>=9.9)return;
  if(q<s.t0+.8){const k=(q-s.t0)/.8,x=968+(sp[0]-968)*k,y=210+(sp[1]-210)*k-Math.sin(k*Math.PI)*22;
   for(let j=1;j<5;j++)R(x+8+j*4,y+j*3+Math.sin(t*12+j)*2,2,2,'rgba(160,220,255,.8)');
   drawCreature(x,y,s.f,1.15,true);R(x+4,y-6,2,2,'#6dffa0');R(x+6,y-4,2,2,'#6dffa0');for(let j=0;j<3;j++)R(x+8+j*2,y-6-j*2,2,2,'#6dffa0')}
  else panFish(sp[0]+ox,sp[1]+oy,s.f,creatureKind(s.f.vb))});
 // puente grúa colgado del toldo: lleva la plantilla entera al cofre
 const gx=777+ox,hang=q>=8.2&&q<9.9?202+oy:183;
 for(const x of[772,846]){F(x,158,2,6,'#8d97a6')}
 F(694,163,156,2.4,'#d9a441');F(694,171,156,2.4,'#b8862e');for(let x=696;x<846;x+=8){for(let k=0;k<6;k++){F(x+k*.7,165.4+k,1.2,1.2,'#8a6a24');F(x+8-k*.7,165.4+k,1.2,1.2,'#8a6a24')}}
 for(const x of[694,842]){F(x,163,8,10.4,'#1a1f29');for(let k=0;k<3;k++)F(x+k*3,163,1.5,10.4,'#ffd23f')}
 F(gx-10,168,20,9,'#c8502f');F(gx-10,168,20,2,'#f0865f');for(const d of[-7,7]){disc(gx+d,167,2,'#2b303c');F(gx+d-.5,166.5,1,1,'#e7edf5')}
 disc(gx,175,3,'#596275');F(gx+Math.cos(q*9)*2-.5,175+Math.sin(q*9)*2-.5,1.2,1.2,'#ffd23f');
 for(const d of[-3,2.4])F(gx+d,177,.8,hang-177,'#c9d3e0');F(gx-13,hang,26,2,'#d9a441');
 if(q>=8.2&&q<9.9){const x=762+ox,y=yL+oy; // bandeja: la plantilla viaja entera
  for(let k=0;k<=8;k++){F(gx-13+(x-gx+13)*k/8,hang+2+(y-18-hang-2)*k/8,1,1,'#c9b27a');F(gx+12+(x+31-gx-12)*k/8,hang+2+(y-18-hang-2)*k/8,1,1,'#c9b27a')}
  F(x,y,32,2.5,'#8a5a30');F(x,y,32,.8,'#c8915a');for(const d of[0,30.5])F(x+d,y-18,1.5,18,'#8a5a30');F(x,y-19,32,1.2,'#d9a441')}
 if(q>=10&&q<10.9)for(let j=0;j<5;j++){const k=cl((q-10-j*.08)/.55,0,1);if(k>0&&k<1)coin(828+56*k-2,229-5*k-Math.sin(k*Math.PI)*26)} // las comisiones pasan al vale coinbase
 // reporte de caja: cabecera + entradas − salidas + coinbase; luego, seguimiento de su entrega
 F(848,168,78,76,'#0d1220');F(849,169,76,74,'#7a5a30');
 if(q<10.9){let IN=0,OUT=0;SEL.forEach((x,i)=>{if(q>=x.t0+.8){const[a,b]=txIO(cn,i,x.f.vb);IN+=a;OUT+=b}});
  const rx=RP&&RT.rb.extras;if(rx?.totalInputs!=null&&landed.length===SEL.length){IN=rx.totalInputs;OUT=rx.totalOutputs-1}
  F(851,171,72,71,'#f3e6c4');F(850,170,74,2,'#c99a45');F(850,241,74,2,'#c99a45');
  txt('REPORTE #'+blockNum(),887,178,'#2b1a0e',6.5);txt('PREV '+blockHash(cn-1),887,185,'#1d3550',5);txt('RAÍZ · '+landed.length+' TX',887,191,'#1d3550',5);
  for(const[y,c,l,v]of[[194,'#a8323a','− ENTRADAS',IN],[205,'#1f7a4a','+ SALIDAS',OUT]]){F(853,y,68,10,c);txt(l,873,y+7,'#fff',5.5);txt(String(v),908,y+7.5,'#fff',7)}
  F(853,216,68,24,'#e8b64c');txt('+ COINBASE',884,222,'#3a2608',5.5);txt('3,125+'+fees,887,230,'#3a2608',7);txt('BLOQUEADA 100 BL.',887,237,'#6b3a10',5);
  F(910,218,.8,3,'#3a2608');F(913,218,.8,3,'#3a2608');F(910,218,3.8,.8,'#3a2608');F(909,220.5,5.8,4,'#3a2608')}
 else{const st=q<11.35?0:p>=T_FOUND+1.5?4:p>=T_FOUND+.2?3:p>=T_FOUND+.12?2:1;F(851,171,72,71,'#141a26');txt('EL REPORTE',887,180,'#ffe9a0',6.5);
  ['EN EL COFRE','SELLADO','A SALA UTXO','APLICADO'].forEach((l,i)=>{const y=195+i*13,ok=i<st;if(i)F(859,y-11,1,8,ok?'#2fbf72':'#3a4356');disc(859.5,y-2,3.6,ok?'#2fbf72':'#3a4356');if(ok)txt('✓',859.5,y,'#fff',5);txt(l,893,y,ok?'#dfffe9':'#6f7f9c',5.5)})}
 // prensa de sello criptográfico: solo baja cuando hay hash válido (sq>=12.4 ⇔ p>=T_FOUND)
 const e=sq<12.4?0:sq<12.52?Math.pow((sq-12.4)/.12,3):sq<12.8?1-Math.abs(Math.sin((sq-12.52)*22))*(12.8-sq)*.35:sq<13.5?1-ez((sq-12.8)/.7):0,ext=Math.round(30*e),hit=sq>=12.52&&sq<13.5;
 {const gear=(x,y,r,a)=>{for(let k=0;k<8;k++){const q=a+k*.785;F(x+Math.cos(q)*(r+1)-1.2,y+Math.sin(q)*(r+1)-1.2,2.6,2.6,'#d9a441')}disc(x,y,r,'#b8862e');disc(x,y,r-3,'#3d2a10');for(let k=0;k<4;k++){const q=a+k*1.571;for(let v=1;v<r-2;v++)F(x+Math.cos(q)*v-.5,y+Math.sin(q)*v-.5,1.2,1.2,'#d9a441')}disc(x,y,1,'#fff6b0')};
  // columnas de hierro colado con guías pulidas
  for(const[x,d]of[[653,1],[743,-1]]){for(let y=150;y<230;y++){const w=12+(y-150)*3/80,l=d>0?x-(w-12):x;F(l,y,w,1.05,'#3a4254');F(l,y,w*.3,1.05,'#5d6880');F(l+w*.7,y,w*.3,1.05,'#232a39')}
   F(x+5,156,2,70,'#e7edf5');F(x+7,156,1,70,'#8d97a6');F(x-5,229,23,3,'#596275');F(x-7,232,27,4,'#2b303c');for(const v of[-4,6,15])F(x+v,233.5,1.5,1.5,'#e7edf5');
   disc(x+6,190,3,hit?'#3dff8a':cp>=T_MINE&&cp<T_FOUND&&Math.sin(t*8)>0?'#ff5a4e':'#3a2326')}
  // corona arqueada con engranajes y placa
  for(let y=126;y<153;y++){const in_=y<136?Math.round((136-y)*1.4):0;F(648+in_,y,114-in_*2,1.05,y<130?'#7b879b':y<146?'#3d4558':'#2b303c')}
  F(648,146,114,1.5,'#d9a441');F(648,152,114,1.5,'#d9a441');for(let x=652;x<760;x+=9)F(x,149,1.5,1.5,'#e7edf5');
  const a=t*(cp>=T_MINE&&cp<T_FOUND?3:.6)+e*9;gear(661,139,7,a);gear(749,139,7,-a);
  F(673,128,64,17,'#b8862e');F(674.5,129.5,61,14,'#14100a');txt('PRENSA DE SELLO',705,135.5,'#ffd86a',5.8);txt('CRIPTOGRÁFICO',705,142,'#ffd86a',5.8);
  // émbolo y matriz
  F(695,153,20,5,'#596275');F(699,155,12,6+ext,'#aab4c0');F(701,155,3,6+ext,'#f4f8fc');F(708,155,3,6+ext,'#6f7a88');for(let y=160;y<158+ext;y+=6)F(698,y,14,1.4,'#596275');
  const y=157+ext;F(683,y,44,4,'#c9d3e0');F(668,y+4,74,3,'#596275');for(const x of[668,737]){F(x,y+1,5,9,'#8d97a6');F(x+1.5,y+3,2,2,'#2b303c')}
  F(682,y+4,46,7,'#3d4558');F(682,y+4,46,1.4,'#8d9ab0');txt('SHA-256d',705,y+10,hit?'#3dff8a':'#9fc8e6',5);
  F(687,y+11,36,2,'#8a6a24');F(690,y+13,30,2,'#d9a441');F(692,y+14.2,26,.8,'#fff6b0')}
 if(sq>=12.52&&sq<13.5){const w=(sq-12.52)/.98;disc(705,202,Math.round(8+w*22),'rgba(255,240,180,'+(.45*(1-w)).toFixed(2)+')');
  g.lineWidth=2;for(let k=0;k<3;k++){const u=w*1.5-k*.2;if(u<=0||u>=1)continue;g.strokeStyle='rgba(255,233,160,'+(1-u).toFixed(2)+')';g.beginPath();g.ellipse(705,204,22+u*62,6+u*28,0,0,7);g.stroke()}
  for(const d of[-1,1])for(let k=0;k<5;k++){const u=(w*2+k*.12)%1;F(705+d*(52+u*26),160-u*12+k*2,3+u*4,3+u*4,'rgba(255,255,255,'+(.5*(1-w)).toFixed(2)+')')}
  txt('¡SELLADO!',782,176-w*14,'#8dffb0',8)}
 const winB=winOf(cn);energy(p,winB);
 // carro + cofre
 const cx=cartX(p);R(cx-26,229,52,6,'#566174');R(cx-20,234,6,6,'#1a1f29');R(cx+14,234,6,6,'#1a1f29');
 if(p>=T_HASH&&p<T_DROP){const k=ez(cl((p-T_HASH)/.7,0,1));chainL(181,228,181+(cx-20-181)*k,228-6*k,0,999)}
 if(q>=10.9&&q<11.35){const k=ez(cl((q-10.9)/.45,0,1));tag(884+(cx-884)*k,208+(219-208)*k-Math.sin(k*Math.PI)*60,false)}
 const op=p>=T_NEW||q<9.9?1:q<11?.5:0,fl=sq>=12.52&&sq<12.9?1-(sq-12.52)/.38:0;
 const cAp=p>=T_NEW?cl((p-T_NEW)/.55,0,1):1,cDy=p>=T_NEW?Math.round(-26*(1-ez(cAp))):0;
 const paid=p>=T_FOUND+.2&&p<T_NEW,cxx=cx-(p>=T_DROP-.2&&p<T_DROP?(p-T_DROP+.2)/.2*12:0);
 if(p<T_DROP||p>=T_NEW){chest(cxx,229+cDy,{open:op,coins:0,lock:0,seal:p>=T_FOUND+.12&&p<T_DROP,glow:fl});
  if(q>=11.35&&p<T_FOUND+.2)tag(cxx,219,false)}
 // recompensa: la coinbase viaja en el reporte sellado hasta la sala UTXO (ver utDiff)
 // cubierta
 {const a=actorState('s',3),on=a.anim==='work',beat=on&&Math.sin(t*10)>0;man(935,236,COLS[3],a.dir||1,{i:3,up:beat,b:beat?2:0})}
 {const a=actorState('s',4),pull=a.anim==='pull',x=pull?762+(Math.sin(t*9)>0?2:0):760;
  if(pull){const hx=gx,hy=180;for(let k=0;k<=12;k++)R(x-5+(hx-x+5)*k/12,226+(hy-226)*k/12,1,1,'#c9b27a')}
  man(x,236,COLS[4],a.dir||1,{i:4,b:pull?1:0,up:a.anim==='work'})}
 {const a=actorState('s',5),x=cx+40,brace=a.anim==='brace',pull=a.anim==='pull';
  if(pull){R(x-20,230,4,6,'#8d97a6');R(x-17,230,13,1,'#c9b27a')}
  man(x,236,COLS[5],a.dir||(p>=T_BACK&&p<T_NEW?1:-1),{i:5,b:brace?2:pull&&Math.sin(t*12)>0?2:0,w:(dataMode==='sim'||RP)&&p>=T_OUT&&p<T_NEW,up:brace})}
 drawUTXO()}
function labelsSea(b){const i=CH.length-1,x=cxOf(CH[i]),y=byOf(CH[i])+bobOf(i)-28;const d=Math.hypot(x-80,y-252-b)+10,k=cl((t-CH[i].born)/SINK,0,1);chainL(80,252+b,x,y,Math.max(d,420+(d-420)*k),SEA+2)}
function water(){const x0=Math.floor((cam.x-W/2/cam.z)/4)*4-8,x1=cam.x+W/2/cam.z+8;
 R(-3400,300,9000,480,'rgba(10,60,110,'+(0.4*(1-day*.55)).toFixed(3)+')');
 for(let x=x0;x<x1;x+=4){const s=300+Math.round(Math.sin(x*.04+t*1.6)*2+Math.sin(x*.013-t)*3);R(x,s,4,2,'#9fc8e6');R(x,s+2,4,6,'rgba(70,140,200,.45)');R(x,314+Math.round(Math.sin(x*.05-t*1.3)*2),4,2,'rgba(255,255,255,.25)')}
 detSea(x0,x1);for(let i=0;i<30;i++){const d=(t*40+i*14)%420;R(110-d,299+Math.sin(i)*2,3,2,'rgba(210,235,255,'+(1-d/420)*.7+')')}
 for(let i=0;i<8;i++)R(1088+i*5+Math.sin(t*3+i)*3,296+Math.sin(t*4+i)*2,3,3,'rgba(230,245,255,.75)');const fk=.85+.15*Math.sin(t*7);for(let y=396;y<SEA+40;y+=8){const sp=(y-396)*.5;R(330-sp,y,330+2*sp,8,'rgba(255,120,40,'+Math.max(0,.05*(1-(y-346)/330))*fk+')')}}
function drawDust(){
 const dustC=['rgba(120,235,255,.56)','rgba(150,255,205,.48)','rgba(255,215,130,.46)','rgba(205,160,255,.48)','rgba(255,160,190,.42)'];
 const dp=Math.max(1,Math.ceil(1/cam.z));
 for(let i=0;i<240;i++){
  const sp=.5+hs(i+21)*1.8,x=-3400+wr(hs(i+11)*9000-S()*sp,9000),y=312+hs(i+61)*315+Math.sin(t*.42+i*1.7)*3,c=dustC[i%dustC.length];
  R(x,y,i%9===0?dp*2:dp,i%14===0?dp*2:dp,c);
  if(i%31===0&&Math.sin(t*1.8+i)>.7)R(x,y-dp,dp,dp,'rgba(255,255,255,.62)');
 }
}
function drawP(){P.forEach(q=>{const k=Math.max(0,q.l/q.m);
  if(!q.s){g.globalAlpha=k;R(q.x,q.y,q.z,q.z,q.c);return}
  const r=Math.round(q.s+(1-k)*8),x=Math.round(q.x),y=Math.round(q.y),lo=Math.round(r*.55);
  g.globalAlpha=Math.min(.55,k*.75);disc(x,y,r,q.c);disc(x-Math.round(r*.3),y-Math.round(r*.35),lo,'#aeb7cc');
  if(k>.85&&q.c!=='#e7edf5')disc(x,y+2,lo,'#ff8a3a')});g.globalAlpha=1}
const LB=[['Red de nodos',-60,222,'#c79bff'],['Hashrate',490,126,'#ff8a3a'],['Mempool',1200,280,'#6fd3ff'],['Prensa de sello criptográfico',705,60,'#ffd23f'],['Cadena',-40,594,'#9aa7bb']];
let TAGS=[];
function plate(txt,sx,sy,col,al,fs){g.globalAlpha=al;g.font='700 '+fs+'px "Courier New",monospace';const w=g.measureText(txt).width+10;
 for(let k=0;k<6&&TAGS.some(a=>Math.abs(a[0]-sx)<(a[2]+w)/2+2&&Math.abs(a[1]-sy)<fs+8);k++)sy-=fs+9;TAGS.push([sx,sy,w]);
 g.fillStyle='rgba(6,10,24,.8)';g.fillRect(sx-w/2,sy-fs-8,w,fs+6);g.fillStyle=col;g.fillRect(sx-w/2,sy-fs-8,w,2);g.fillRect(sx-w/2,sy-4,w,2);
 g.fillStyle='#fff';g.textAlign='center';g.fillText(txt,sx,sy-8);g.textAlign='left';g.globalAlpha=1}
const sc=(x,y,b)=>[(x-cam.x)*cam.z+W/2,(y+(b||0)-cam.y)*cam.z+H/2];
function plateC(txt,sx,sy,col,al,fs){g.font='700 '+fs+'px "Courier New",monospace';const w=g.measureText(txt).width+14;
 plate(txt,cl(sx,w/2+8,W-w/2-8),cl(sy,fs+16,H-8),col,al,fs)}
let last=0;
function legend(){const n=BANDS.length,sw=Math.min(30,(W-60)/n),w=n*sw+44,x=W-w-8,y=92;
 g.font='700 9px "Courier New",monospace';g.textAlign='center';g.fillStyle='rgba(6,10,24,.85)';g.fillRect(x,y,w,16);g.fillStyle='#fff';g.fillText('sat/vB',x+21,y+11);
 BANDS.forEach((b,i)=>{const X=x+42+i*sw;g.fillStyle=b[2];g.fillRect(X,y+2,sw-1,12);g.fillStyle='#06101c';
  g.fillText(String(i?BANDS[i-1][0]:0).replace(/^0\./,'.')+(i==n-1?'+':''),X+sw/2,y+11,sw-1)});g.textAlign='left'}
function stepInfo(){const p=cp,used=SEL.reduce((a,s)=>a+(qt(p)>=s.t0+.8?s.f.vb:0),0),k=Math.floor(t*6);
 return p<9.6?['1/6 · ELEGIR Y PESAR',RP?'muestra: '+num(used)+' vB'+(RT.rb.weight?' · bloque real: '+num(Math.round(RT.rb.weight/4))+' vB':''):used+'/'+CAP+' vB · cada tx deja su ficha de fee']
 :p<T_HASH?['2/6 · ARMAR REPORTE CAJA','cabecera + vale coinbase sin cobrar']
 :p<T_MINE?['3/6 · ENGANCHAR HASH ANTERIOR','plantilla fijada · prev '+blockHash(cn-1)+'…']
 :p<T_FOUND?RP?['4/6 · MINAR (reconstrucción)','ya estaba minado · nonce real '+(RT.rb.nonce??'—')]:['4/6 · MINAR','nonce '+hexRnd(k+31,8)+' → '+badHash(k)+'… no']
 :p<T_DROP?['5/6 · NONCE VÁLIDO Y PRENSA','hash '+blockHash(cn)+' · el vale ya vale']
 :['6/6 · PROPAGAR Y MUTAR UTXO','cofre a la cadena · diff al estado UTXO']}
function stepHud(){const[a,b]=stepInfo(),col=cp>=T_FOUND&&cp<T_OUT?'#3dff8a':'#ffd23f';
 g.font='700 11px "Courier New",monospace';
 const w=Math.min(W-16,Math.max(g.measureText(a).width,g.measureText(b).width)+20),x=W/2-w/2,y=116;
 g.fillStyle='rgba(6,10,24,.82)';g.fillRect(x,y,w,34);g.fillStyle=col;g.fillRect(x,y,w,2);
 g.textAlign='center';g.fillText(a,W/2,y+14);g.fillStyle='#fff';g.fillText(b,W/2,y+28);g.textAlign='left';explain()}

// ---------- calderas electronicas: nonces -> sellador
// ---------- red de nodos: barcos en el horizonte (representativos, no son peers reales)
const NODOS=[[-170,1],[-28,.8],[38,.65]],NET={rp:0,in:-99,out:-99,p:0};
function nodos(b){const p=cp,live=dataMode==='sim'||RP,on=live||!!RT.b,px=1/cam.z,d=Math.max(3.5,3.5*px);
 if(RP&&!NET.rp)NET.in=fxT;NET.rp=RP;
 if(live&&NET.p<T_DROP&&p>=T_DROP)NET.out=fxT-(paused&&dataMode==='sim'?.7:0);NET.p=p;
 const o=fxT-NET.out,i=fxT-NET.in,relay=o>=1.4&&o<3;
 const pt=(A,C,B,u)=>[0,1].map(j=>(1-u)*(1-u)*A[j]+2*u*(1-u)*C[j]+u*u*B[j]);
 const link=(A,C,B,col)=>{g.strokeStyle=col;g.lineWidth=1.2*px;g.setLineDash([3*px,5*px]);g.beginPath();g.moveTo(...A);g.quadraticCurveTo(...C,...B);g.stroke();g.setLineDash([])};
 const dot=(q,z,c)=>F(q[0]-z/2,q[1]-z/2,z,z,c);
 NODOS.forEach(([x,s],k)=>{const A=[297,43+b],T=[x+10*s,290-35*s],C=[(297+x)/2,-10-Math.abs(x-297)*.07];
  link(A,C,T,'rgba(199,155,255,.4)');
  if(on){dot(pt(A,C,T,(fxT*.2+k*.17)%1),d,'#6fd3ff');dot(pt(A,C,T,1-(fxT*.17+k*.31)%1),d,'#8dffd0')}
  const u=o>=0&&o<1.4?o/1.4:i>=0&&i<1.4?1-i/1.4:-1;
  if(u>=0){const q=pt(A,C,T,u);dot(q,d*2.6,'#7a5a10');dot(q,d*1.9,'#ffd23f')}
  const col=o>=1.4&&o<2.4?'#ffd23f':(o>=2.4&&o<6)||(i>=0&&i<6)?'#3dff8a':'#8d97a6';
  blob([[x-36*s,290],[x+40*s,290],[x+28*s,303],[x-28*s,303]],'#222c3d');F(x-36*s,289,76*s,1.6*s,'#8d97a6');
  F(x-20*s,290-12*s,23*s,11*s,'#46506a');for(let j=0;j<3;j++)F(x-17*s+j*7*s,290-9*s,3*s,3*s,'#ffe9a0');
  F(x+10*s-.8,290-34*s,1.6,34*s,'#aab4c0');F(x+4*s,290-27*s,13*s,1.2,'#aab4c0');
  F(x+11*s,290-33*s,11*s,7*s,col);F(x+8*s,290-37*s,4*s,4*s,col);
  txt('NODO '+(k+1),x,299,'#c9d3e0',7*s)});
 for(const k of[0,1]){const[x,s]=NODOS[k],[x2,s2]=NODOS[k+1],A=[x+10*s,290-35*s],B=[x2+10*s2,290-35*s2],C=[(x+x2)/2,215];
  link(A,C,B,'rgba(141,255,208,.35)');if(on)dot(pt(A,C,B,(fxT*(relay?.9:.25)+k*.3)%1),relay?d*1.8:d,relay?'#ffd23f':'#8dffd0')}}
let CARTEL=false;try{CARTEL=localStorage.getItem('barco-carteles')==='1'}catch(e){}
function frame(ms){const dt=Math.min(.05,(ms-last)/1000||0);last=ms;
 clock(dt);const np=P.length;
 if(dataMode!=='sim'||!paused)fxT+=dt*(dataMode==='sim'?slow:1);
 actorFrame();
 day+=(dayTarget-day)*Math.min(1,dt*3);
 if(tgt){const k=Math.min(1,dt*4);cam.x+=(tgt.x-cam.x)*k;cam.y+=(tgt.y-cam.y)*k;cam.z+=(tgt.z-cam.z)*k}
 cam.x=cl(cam.x,histMin(),4600);cam.y=cl(cam.y,-100,2800);
 g.setTransform(D,0,0,D,0,0);g.clearRect(0,0,W,H);
 g.setTransform(cam.z*D,0,0,cam.z*D,(W/2-cam.x*cam.z)*D,(H/2-cam.y*cam.z)*D);
 HD.length=0;const b=Math.round(Math.sin(t*1.1)*2);if(shk>0)g.translate((Math.random()-.5)*shk*6,(Math.random()-.5)*shk*6);
 ride();if(inHist())histFrame();else{bg();nodos(b);trail();labelsSea(b);water();abyss();drawSchools();drawDust();drawLimits();g.save();g.translate(0,b);ship(b);g.restore();drawQTX();drawBuoys();drawP();if(paused&&dataMode==='sim')P.length=Math.min(P.length,np);histChests(false)}
 if(HL&&ms<HL.end){g.strokeStyle='#fff6b0';g.lineWidth=2;HL.r.forEach(r=>g.strokeRect(r[0],r[1],r[2],r[3]))}
 g.setTransform(D,0,0,D,0,0);
 TAGS=[];const al=cl((3.2-cam.z)/1.4,0,1);if(CARTEL&&al>0)LB.forEach(l=>{const q=sc(l[1],l[2]);plate(l[0],q[0],q[1],l[3],al,12)});
 const an=cl((cam.z-ZN())/.5,0,1);if(an>0)HD.forEach(h=>{const q=sc(h.x,h.y,b),fs=Math.max(10,Math.min(20,cam.z*5));plate(h.nm,q[0],q[1],h.col,an,fs)});
 if(an>0)VG.forEach(v=>{const q=sc(v.x,v.y-19*SC+v.ly,b),fs=Math.max(9,Math.min(16,cam.z*4));plate(v.nm,q[0],q[1],'#c79bff',an,fs)});
 const sea=CARTEL&&(cam.z<ZN()||cam.x>1000);
 if(sea){const cs=[0,1,2].map(i=>{const v=medOf(i);return v==null?'—':v});
  plateC('PRÓXIMOS BLOQUES · '+cs.join(' · ')+' sat/vB',W,86,'#8dffd0',1,10)}
 if(sea)legend();if(CARTEL)seaKey();if(CARTEL){if(dataMode==='sim'||RP)stepHud();if(dataMode!=='sim')realHud()}else if(dataMode==='sim')explain();loading();
 requestAnimationFrame(frame)}
requestAnimationFrame(frame);
// ---------- controles
function zoomAt(f,px,py){const nz=cl(cam.z*f,.12,12),wx=(px-W/2)/cam.z+cam.x,wy=(py-H/2)/cam.z+cam.y;cam.z=nz;cam.x=wx-(px-W/2)/nz;cam.y=wy-(py-H/2)/nz}
const ptr=new Map();let pd=0;
cv.addEventListener('pointerdown',e=>{cv.setPointerCapture(e.pointerId);ptr.set(e.pointerId,[e.clientX,e.clientY]);tgt=null;hide();pd=0});
cv.addEventListener('pointermove',e=>{if(!ptr.has(e.pointerId))return;const o=ptr.get(e.pointerId);
 if(ptr.size==1){cam.x-=(e.clientX-o[0])/cam.z;cam.y-=(e.clientY-o[1])/cam.z;ptr.set(e.pointerId,[e.clientX,e.clientY])}
 else{ptr.set(e.pointerId,[e.clientX,e.clientY]);const [a,c]=[...ptr.values()],d=Math.hypot(a[0]-c[0],a[1]-c[1]);if(pd)zoomAt(d/pd,(a[0]+c[0])/2,(a[1]+c[1])/2);pd=d}});
const up=e=>{ptr.delete(e.pointerId);pd=0};cv.addEventListener('pointerup',up);cv.addEventListener('pointercancel',up);
cv.addEventListener('wheel',e=>{e.preventDefault();tgt=null;zoomAt(Math.exp(-e.deltaY*.0015),e.clientX,e.clientY)},{passive:false});
let tap0=null;cv.addEventListener('pointerdown',e=>tap0=ptr.size>1?null:[e.clientX,e.clientY]);
cv.addEventListener('pointerup',e=>{if(!tap0||cam.z<=ZN()||Math.hypot(e.clientX-tap0[0],e.clientY-tap0[1])>8)return;
 const x=(e.clientX-W/2)/cam.z+cam.x,y=(e.clientY-H/2)/cam.z+cam.y,boil=i=>[[BX[i]-38,270,76,112],[[174,210,246][i]-3,276,38,99]],shelf=[[736,262,192,132]];
 const A=[0,1,2].map(i=>[BX[i]-42,380,boil(i)]).concat([[935,236,[[760,180,88,56]]],[760,236,[[694,160,156,24]]],[cartX(cp)+40,236,[[cartX(cp)-28,198,56,42]]],
  [VG[0].x,VG[0].y,[[96,232,60,40]]],[VG[1].x,VG[1].y,[[650,62,110,174]]],[VG[2].x,VG[2].y,[[928,164,102,150]]],[libX,MARI.wy,shelf]]);
 if(x>736&&x<932&&y>262&&y<394&&UT.slots){const d=v=>Math.hypot(v.x+v.w/2-x,v.y-v.hh/2-y),n=UT.slots.reduce((a,v)=>d(v)<d(a)?v:a);MARI.req=[n,'tap'];return}
 const h=A.find(a=>Math.abs(x-a[0])<13&&y>a[1]-30&&y<a[1]+4);if(h)HL={r:h[2],end:performance.now()+1600}});
let lastTap=0;cv.addEventListener('pointerup',e=>{if(!tap0||Math.hypot(e.clientX-tap0[0],e.clientY-tap0[1])>8)return;const now=performance.now();
 if(now-lastTap<320){tgt={x:(e.clientX-W/2)/cam.z+cam.x,y:(e.clientY-H/2)/cam.z+cam.y,z:Math.min(12,cam.z*2.2)};lastTap=0}else lastTap=now});
const FO={nod:()=>({x:75,y:170,z:Math.max(.17,Math.min(1.6,W/600,H/420))}),all:()=>({x:830,y:400,z:fitZ()}),cal:()=>({x:442,y:318,z:Math.min(4,W/580)}),red:()=>({x:1060,y:290,z:Math.min(4,W/340)}),blq:()=>({x:830,y:200,z:Math.min(3.5,W/460)}),cad:()=>({x:40,y:470,z:Math.min(1.5,H/560)}),ras:()=>({x:-700,y:520,z:Math.min(.9,W/1500)}),utxo:()=>({x:864,y:322,z:Math.min(6,W/272,H/215)}),boy:()=>{const z=Math.min(2.2,W/350);return{x:BUX[0],y:240+H/2/z,z}}};
// ---------- pausa, paso a paso y media velocidad
let paused=false,goal=null,slow=1;
const pz=document.getElementById('pz'),st=document.getElementById('st'),vl=document.getElementById('vl');
const look=(x,y,w)=>()=>({x,y,z:Math.min(4.5,W/w)});
const STOPS=[[7,look(895,190,290)],[9.25,look(970,200,190)],[12.5,look(780,205,210)],[14.8,look(765,205,230)],[17.5,look(465,240,500)],[19.45,look(705,150,170)],[20.6,look(551,198,170)],[23,()=>FO.utxo()]];
const pzTxt=()=>{pz.textContent=paused?'▶ Seguir':'⏸ Pausa'};
pz.onclick=()=>{if(dataMode!=='sim')return;paused=!paused;goal=null;pzTxt();hide()};
st.onclick=()=>{if(dataMode!=='sim'||goal!=null)return;const n=Math.floor(t/CYC),p=t-n*CYC;let i=STOPS.findIndex(v=>v[0]>p+.3),c=n;if(i<0){i=0;c++}
 goal=c*CYC+STOPS[i][0];paused=false;tgt=STOPS[i][1]();pzTxt();hide()};
vl.onclick=()=>{slow=slow===1?.5:1;vl.style.borderColor=slow<1?'#ffd23f':'';vl.setAttribute('aria-pressed',slow<1?'true':'false');hide()};
function clock(dt){if(dataMode!=='sim'){realTick(dt);return}
 if(goal!=null){let left=Math.min(goal-t,dt*5);while(left>1e-6){const h=Math.min(.05,left);t+=h;upd(h);left-=h}
  if(goal-t<1e-3){goal=null;paused=true;pzTxt()}}
 else if(!paused){t+=dt*slow;upd(dt*slow)}
 if(paused)shk=0}
function explain(){if(!paused||dataMode!=='sim')return;const p=cp,
 x=p<8.7?['El nodo comprueba cada tx contra el set UTXO','y llena el bloque hasta su límite de tamaño.']
 :p<10.2?['Ejemplo: esta tx no cumple las reglas.','No entra en el bloque ni paga comisión.']
 :p<T_HASH?['Con las tx elegidas se arma la plantilla:','cabecera y coinbase (subsidio + comisiones).']
 :p<T_MINE?['La cabecera apunta al hash anterior:','así cada bloque queda enlazado a la cadena.']
 :p<T_FOUND?['Los ASIC varían el nonce y repiten el hash','hasta que quede por debajo del target.']
 :p<T_FOUND+1?['Hash válido: cualquier nodo puede','comprobarlo con muy poco cálculo.']
 :p<T_DROP?['Subsidio + comisiones: un UTXO del minero','que no puede gastarse hasta pasar 100 bloques.']
 :['El bloque se propaga; cada nodo lo valida','y actualiza su propio set UTXO.'];
 g.font='700 11px "Courier New",monospace';const w=Math.min(W-12,Math.max(...x.map(a=>g.measureText(a).width))+20);
 g.fillStyle='rgba(6,10,24,.9)';g.fillRect(W/2-w/2,154,w,36);g.fillStyle='#8fc4ff';g.fillRect(W/2-w/2,154,2,36);
 g.fillStyle='#fff';g.textAlign='center';x.forEach((a,i)=>g.fillText(a,W/2,168+i*15));g.textAlign='left'}
const ui=document.getElementById('ui'),mn=document.getElementById('mn');
const menu=v=>{ui.classList.toggle('open',v);mn.textContent=v?'✕ Cerrar':'☰ Menú';mn.setAttribute('aria-expanded',v?'true':'false')};let mo=false;
mn.onclick=()=>{mo=!mo;menu(mo);hide()};
const hb=document.getElementById('hb'),hbText=()=>{hb.textContent='🪧 Carteles: '+(CARTEL?'sí':'no');hb.setAttribute('aria-pressed',String(CARTEL))};hbText();
hb.onclick=()=>{CARTEL=!CARTEL;try{localStorage.setItem('barco-carteles',CARTEL?'1':'0')}catch(e){}hbText();hide()};
document.querySelectorAll('[data-f]').forEach(b=>b.onclick=()=>{tgt=FO[b.dataset.f]();mo=false;menu(false);hide()});
const dn=document.getElementById('dn'),dni=document.getElementById('dni');
const dm=document.getElementById('dm'),dmt=document.getElementById('dmt'),datawait=document.getElementById('datawait');
const dnSet=v=>{dayTarget=v?1:0;dn.classList.toggle('day',!!v);dni.textContent=v?'☀':'☾';dn.setAttribute('aria-label',v?'Modo sol: pasar a noche':'Modo luna: pasar a día');dn.setAttribute('aria-pressed',v?'true':'false')};
const modeSet=v=>{dataMode=v==='real'?'real':'sim';const real=dataMode==='real';
 dm.classList.toggle('real',real);dmt.textContent=real?'REAL':'SIMULADO';
 dm.setAttribute('aria-label',real?'Datos reales: volver a simulado':'Datos simulados: pasar a modo real');
 dm.setAttribute('aria-pressed',real?'true':'false');datawait.classList.toggle('on',real)};
dm.onclick=()=>{modeSet(dataMode==='sim'?'real':'sim');hide()};dn.onclick=()=>{dnSet(!dayTarget);hide()};modeSet('sim');dnSet(0);
const rmp=document.getElementById('rmp'),rmb=document.getElementById('rm');
const rmSet=v=>{rmp.classList.toggle('on',v);rmb.setAttribute('aria-expanded',v?'true':'false')};
rmb.onclick=()=>{rmSet(!rmp.classList.contains('on'));hide()};
document.getElementById('rmx').onclick=()=>rmSet(false);
rmp.addEventListener('click',e=>{if(e.target===rmp)rmSet(false)});
addEventListener('keydown',e=>{if(e.key==='Escape'&&rmp.classList.contains('on'))rmSet(false)});
document.getElementById('p').onclick=()=>{tgt=null;zoomAt(1.4,W/2,H/2)};document.getElementById('m').onclick=()=>{tgt=null;zoomAt(1/1.4,W/2,H/2)};
function hide(){document.getElementById('h').style.opacity=0}setTimeout(hide,7000);
// ---------- historial infinito, explorador de bloques y buscador
let conf={src:'mempool',url:'http://localhost:3110'};try{Object.assign(conf,JSON.parse(localStorage.getItem('barco-fuente')))}catch(e){}
const base=()=>conf.src==='core'?(location.protocol==='file:'?'http://localhost:8400':location.origin):conf.src==='brk'?conf.url:conf.src==='bitview'?'https://bitview.space':'https://mempool.space';let API=base()+'/api';
let tip=null,H0=840000+Math.floor((Date.now()-Date.UTC(2024,3,20))/6e5)-15,req=0,rideT=null;
const chX=h=>cxOf(CH[0])+240*(h-H0),histMin=()=>chX(0)-100,inHist=()=>cam.x+W/2/cam.z<-300;
function histChests(all){const base=cxOf(CH[0]),hw=W/2/cam.z+260,rx=cam.x+OX,top=H0+CH.length-1;
 for(let h=Math.max(0,H0+Math.ceil((rx-hw-base)/240)),e=Math.min(top,H0+Math.floor((rx+hw-base)/240));h<=e;h++){
  const i=h-H0,x=base+240*i-OX,old=all||i<0,y=old?SEA+2:byOf(CH[i]);
  if(old){if(h<top)chainL(x+20,y-10,x+220,y-10,0,SEA+2);chest(x,y,{lock:1})}
  if(cam.z>.35)txt('#'+h,x,y-36,'#ffd479',9)}}
function histFrame(){const rx=cam.x;OX=rx;cam.x=0;g.setTransform(cam.z*D,0,0,cam.z*D,W/2*D,(H/2-cam.y*cam.z)*D);bg();histChests(true);cam.x=rx;OX=0}
// la cámara acompaña a la cadena mientras miras el pasado, para que los cofres no se escapen
function ride(){const d=rideT==null?0:V*(t-rideT);rideT=t;if(inHist()){cam.x-=d;if(tgt)tgt.x-=d}
 const away=cam.x+W/2/cam.z<-200||cam.x>2600;if(bk.hidden===away)bk.hidden=!away}
document.head.insertAdjacentHTML('beforeend',`<style>
#sb,#bk,#ex{position:fixed;z-index:30;font:700 12px "Courier New",monospace;color:#e8eef8}
#sb{left:8px;top:48px;display:flex;gap:4px;width:min(330px,calc(100% - 16px))}
#sb input{flex:1;min-width:0;font-size:16px}
#sb input,#sb button,#bk,#exx,#more{background:#0d1626;color:#e8eef8;border:1px solid #d9a441;border-radius:6px;padding:7px 9px;font-family:inherit}
#bk{left:8px;top:92px}
#ex{right:0;top:0;bottom:0;width:min(400px,100%);box-sizing:border-box;overflow:auto;padding:12px;background:#0a1220f7;border-left:3px solid #d9a441;overflow-wrap:anywhere}
#ex[hidden],#bk[hidden]{display:none}
#ex a{color:#7fe9ff}#ex h2{color:#ffd479;margin:10px 0;font-size:18px}
#ex .r{display:flex;justify-content:space-between;gap:10px;padding:4px 0;border-bottom:1px solid #22314a}
#tank{width:100%;background:linear-gradient(#10446a,#06203b);border:2px solid #7a4c29;border-radius:8px;cursor:pointer}
@media(max-width:700px){#ex{top:38%;border-left:0;border-top:3px solid #d9a441}}
#ex{inset:2vh 2vw;width:auto;max-width:1150px;margin:auto;padding:16px 20px;border:3px solid #d9a441;border-radius:14px;font-size:13px;box-shadow:0 0 0 100vmax #0009}
#exx{position:sticky;top:0;float:right;z-index:2}
.hd{display:flex;flex-wrap:wrap;gap:16px;align-items:center}.hd h2{font-size:30px!important;margin:0!important}#cof{width:150px;height:100px}
.nv{display:flex;gap:12px;flex-wrap:wrap}.nv button,#ex summary{cursor:pointer;background:#16243c;color:#ffd479;border:1px solid #d9a441;border-radius:6px;padding:8px 14px;font:inherit}
.cds{display:grid;grid-template-columns:repeat(auto-fit,minmax(155px,1fr));gap:10px;margin:14px 0}.cd{background:#132038;border:1px solid #2c4166;border-radius:10px;padding:10px}.cd b{display:block;font-size:19px;color:#ffd479;margin:5px 0}
.bar{height:18px;background:#132038;border:1px solid #7a4c29;border-radius:9px;overflow:hidden}.bar i{display:block;height:100%;background:#d9a441}
.rg{display:flex}.rg span{flex:1;text-align:center;color:#06101f;padding:5px 2px}
#fch{background:#132038;border:1px solid #2c4166;border-radius:10px;padding:8px 0}#fch p{margin:8px 12px}#fch svg{display:block;font:700 11px "Courier New",monospace}
#tank{display:block;box-sizing:content-box;width:calc(100% - 4px)!important}#tinfo{min-height:36px;padding:8px 0}
.two{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:24px;margin-bottom:14px}
.hb{display:grid;grid-template-columns:70px 1fr 52px;gap:8px;margin:5px 0}.hb em{background:#132038}.hb i{display:block;height:14px}
@media(max-width:700px){#ex{inset:0;border-radius:0;padding:10px}}
</style>`);
document.body.insertAdjacentHTML('beforeend','<form id="sb"><input id="sq" aria-label="Buscar cofre, transacción o wallet" placeholder="Cofre nº, txid o wallet"><button>Buscar</button></form><button id="bk" hidden>⚓ Volver al barco</button><aside id="ex" hidden role="dialog" aria-label="Explorador"><button id="exx">Cerrar</button><div id="exb"></div></aside>');
const [sb,sq,bk,ex,exx,exb]=['sb','sq','bk','ex','exx','exb'].map(i=>document.getElementById(i));
const esc=s=>String(s).replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';'),num=n=>Number(n).toLocaleString(LOC()),btc=s=>(s/1e8).toLocaleString(LOC(),{maximumFractionDigits:8})+' BTC';
const link=(k,v,s)=>`<a href="#" data-k="${k}" data-v="${esc(v)}">${esc(s??v)}</a>`,row=(a,b)=>`<div class="r"><span>${a}</span><span>${b}</span></div>`;
// Bitcoin Core vía puente local: traduce las rutas de la API a RPC
const CORE=(()=>{
const rpc=async(method,...params)=>{const r=await fetch('/rpc',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({id:1,method,params})});
 const j=await r.json().catch(()=>null);if(!j||j.error)throw j?.error?.code===-5?404:r.status;return j.result};
const sat=v=>Math.round((v||0)*1e8),sum=l=>l.reduce((a,o)=>a+(o?.value||0),0),TYPE={pubkeyhash:'p2pkh',scripthash:'p2sh',witness_v0_keyhash:'v0_p2wpkh',witness_v0_scripthash:'v0_p2wsh',witness_v1_taproot:'v1_p2tr',nulldata:'op_return'};
const out=o=>{const s=o.scriptPubKey;return{value:sat(o.value),scriptpubkey:s.hex,scriptpubkey_asm:s.asm,scriptpubkey_type:TYPE[s.type]||s.type,scriptpubkey_address:s.address}};
const seen=new Map;
async function block(hash){if(seen.has(hash))return seen.get(hash);
 const[b,s]=await Promise.all([rpc('getblock',hash,1),rpc('getblockstats',hash)]),cb=await rpc('getrawtransaction',b.tx[0],1,hash).catch(()=>null);
 const tag=(cb?.vin[0].coinbase.match(/../g)||[]).map(h=>String.fromCharCode(parseInt(h,16))).join('').match(/\/([ -.0-~]{3,30})\//),p=s.feerate_percentiles;
 const r={id:hash,height:b.height,version:b.version,timestamp:b.time,tx_count:b.nTx,size:b.size,weight:b.weight,merkle_root:b.merkleroot,previousblockhash:b.previousblockhash,nonce:b.nonce,bits:b.bits,difficulty:b.difficulty,
  extras:{totalFees:s.totalfee,medianFee:p[2],feeRange:[s.minfeerate,...p,s.maxfeerate],reward:s.subsidy+s.totalfee,totalInputs:s.ins,totalOutputs:s.outs,pool:{name:tag?tag[1]:'desconocido'}}};
 seen.set(hash,r);if(seen.size>50)seen.delete(seen.keys().next().value);return r}
let mp=null,at=0;
function projected(){if(mp&&Date.now()-at<30000)return mp;at=Date.now();return mp=rpc('getrawmempool',true).then(m=>{
 const l=Object.entries(m).map(([txid,e])=>({txid,fee:sat(e.fees.base),vsize:e.vsize_adjusted??e.vsize,value:0,rate:1e8*(e.fees.chunk!=null?e.fees.chunk/(e.chunkweight/4):e.fees.ancestor/e.ancestorsize)})).sort((a,b)=>b.rate-a.rate);
 const B=[[]];let v=0;for(const x of l){if(v+x.vsize>1e6&&B.length<8){B.push([]);v=0}B[B.length-1].push(x);v+=x.vsize}return B}).catch(e=>{mp=null;throw e})}
const meta=l=>{const v=l.reduce((a,x)=>a+x.vsize,0),r=l.map(x=>x.rate).reverse(),q=f=>r[Math.floor(f*(r.length-1))]||0;return{blockSize:v,blockVSize:v,nTx:l.length,totalFees:l.reduce((a,x)=>a+x.fee,0),medianFee:q(.5),feeRange:[0,.1,.25,.5,.75,.9,1].map(q)}};
async function tx(id){const q=await rpc('getrawtransaction',id,2),h=q.blockhash?await rpc('getblockheader',q.blockhash):null;
 const vin=await Promise.all(q.vin.map(async(v,i)=>{if(v.coinbase)return{is_coinbase:true,scriptsig:v.coinbase,sequence:v.sequence,witness:v.txinwitness};
  const p=v.prevout||(i<100?await rpc('getrawtransaction',v.txid,1).then(t=>t.vout[v.vout]).catch(()=>null):null);
  return{txid:v.txid,vout:v.vout,sequence:v.sequence,scriptsig_asm:v.scriptSig?.asm,witness:v.txinwitness,prevout:p&&out(p)}}));
 const vout=q.vout.map(out);
 return{txid:q.txid,version:q.version,locktime:q.locktime,size:q.size,weight:q.weight,vin,vout,fee:q.fee!=null?sat(q.fee):vin[0].is_coinbase?0:sum(vin.map(v=>v.prevout))-sum(vout),
  status:h?{confirmed:true,block_height:h.height,block_hash:q.blockhash,block_time:h.time}:{confirmed:false}}}
async function spends(id){const q=await rpc('getrawtransaction',id,1);return Promise.all(q.vout.slice(0,50).map(async(_,n)=>{if(await rpc('gettxout',id,n))return{spent:false};
 const s=await rpc('gettxspendingprevout',[{txid:id,vout:n}]).catch(()=>null);return s?.[0]?.spendingtxid?{spent:true,txid:s[0].spendingtxid}:null}))}
return async p=>{let m;
 if(p==='/blocks/tip/height')return rpc('getblockcount');
 if(p==='/v1/blocks')return[await block(await rpc('getbestblockhash'))];
 if(p==='/v1/fees/mempool-blocks')return(await projected()).map(meta);
 if(p==='/server/sync'){const i=await rpc('getblockchaininfo');return{blocks_behind:i.headers-i.blocks}}
 if(p.includes('hashrate'))return{currentHashrate:await rpc('getnetworkhashps',4320)};
 if(m=p.match(/^\/mempool-blocks\/(\d+)/))return{transactions:(await projected())[+m[1]]||[]};
 if(m=p.match(/^\/block-height\/(\d+)/))return rpc('getblockhash',+m[1]);
 if(m=p.match(/^\/v1\/block\/(\w+)\/summary/))return(await rpc('getblock',m[1],2)).tx.map(t=>{const fee=sat(t.fee);return{txid:t.txid,fee,vsize:t.vsize,rate:fee/t.vsize,value:sum(t.vout.map(out))}});
 if(m=p.match(/^(?:\/v1)?\/block\/(\w+)$/))return block(m[1]);
 if(m=p.match(/^\/tx\/(\w+)\/outspends/))return spends(m[1]);
 if(m=p.match(/^\/tx\/(\w+)$/))return tx(m[1]);
 throw 404}})();
const get=async(p,txt_)=>{if(conf.src==='core')return CORE(p);const r=await fetch(API+p);if(!r.ok)throw r.status;return txt_?r.text():r.json()};
const show=h=>{ex.hidden=false;exb.innerHTML=h;ex.scrollTop=0};
const fail=e=>show(`<h2>No se pudo leer</h2><p>${e===404||e===400?'La red no encuentra ese dato. Revisa lo que has escrito.':'Sin conexión con la fuente de datos elegida. Revísala en el botón SIMULADO/REAL.'}</p>`);
function fly(h){const z=1.4,x=chX(h),y=SEA-60;
 if(Math.abs(cam.x-x)>3000){cam.x=x+900;cam.y=y;cam.z=z}tgt={x,y,z}}
function pez(k,x,y,s,col,d){k.fillStyle=col;k.beginPath();k.ellipse(x,y,s*.5,s*.3,0,0,7);k.fill();k.beginPath();k.moveTo(x-d*s*.4,y);k.lineTo(x-d*s*.75,y-s*.28);k.lineTo(x-d*s*.75,y+s*.28);k.fill();
 k.fillStyle='#fff';k.fillRect(x+d*s*.2,y-s*.12,s*.11,s*.11);k.fillStyle='#000';k.fillRect(x+d*s*.23,y-s*.09,s*.05,s*.05)}
const $id=i=>document.getElementById(i),dec=v=>Number(v).toLocaleString(LOC(),{maximumFractionDigits:v<10?2:0});
async function showBlock(h){const id=++req;show(`<h2>Cofre #${h}</h2><p>Subiendo el cofre…</p>`);
 if(tip!=null&&h>tip){show(`<h2>Cofre #${h}</h2><p>Este cofre es de la simulación: ese bloque todavía no existe en la red.</p>`);return}
 try{const hash=await get('/block-height/'+h,true),b=await get('/v1/block/'+hash),x=b.extras||{};if(id!==req)return;
  const card=(l,v,s='')=>`<div class="cd"><small>${l}</small><b>${v}</b><small>${s}</small></div>`,pct=Math.min(100,b.weight/4e4),min=Math.max(0,Math.round((Date.now()/1000-b.timestamp)/60)),
   ago=min<60?min+' min':min<2880?Math.round(min/60)+' h':num(Math.round(min/1440))+' días';
  show(`<div class="hd"><canvas id="cof" width="180" height="120"></canvas><div><h2>Cofre #${h}</h2><div>${new Date(b.timestamp*1000).toLocaleString(LOC())} · hace ${ago}</div><div>${tip!=null?num(tip-h+1)+' confirmaciones · ':''}minado por ${esc(x.pool?.name||'desconocido')}</div></div>
  <div class="nv">${h>0?link('block',h-1,'◀ #'+(h-1)):''} ${tip==null||h<tip?link('block',h+1,'#'+(h+1)+' ▶'):''}</div></div>
  <div class="cds">${card('Peces',num(b.tx_count),'transacciones')+card('Comisiones',x.totalFees!=null?btc(x.totalFees):'—')+card('Comisión mediana',x.medianFee!=null?dec(x.medianFee):'—','sat/vB')+card('Recompensa',x.reward!=null?btc(x.reward):'—','subsidio + comisiones')+card('Tamaño',dec(b.size/1e6)+' MB',dec(b.weight/1e6)+' MWU')}</div>
  <div>Cofre lleno al ${dec(pct)} %</div><div class="bar"><i style="width:${pct}%"></i></div>
  ${x.feeRange?`<p>Rango de comisiones, de mínima a máxima (sat/vB)</p><div class="rg">${x.feeRange.map(v=>`<span style="background:${bcol(v)}">${dec(v)}</span>`).join('')}</div>`:''}
  <h3>Cómo se llenó el cofre: comisión por peso (sat/vB)</h3><div id="fch"><p>Midiendo las comisiones…</p></div>
  <p class="nv"><button id="vmap">Mapa del bloque</button><button id="vfish">Pecera viva</button></p><canvas id="tank"></canvas><div id="tinfo">Cargando los peces…</div>
  <div class="two"><div><h3>Espacio por comisión (sat/vB)</h3><div id="hist"></div></div><div><h3>Ballenas: mayores importes</h3><div id="top"></div></div></div>
  <details><summary>Datos técnicos</summary>${row('Hash',esc(hash))+row('Bloque anterior',h>0?link('block',h-1,b.previousblockhash):'—')+row('Raíz Merkle',esc(b.merkle_root))+row('Nonce',b.nonce)+row('Bits',b.bits)+row('Dificultad',num(Math.round(b.difficulty)))+row('Versión','0x'+b.version.toString(16))}</details>`);
  {const g0=g;g=$id('cof').getContext('2d');g.scale(3,3);chest(30,39,{open:1});g=g0}
  let txs;try{txs=await get(`/v1/block/${hash}/summary`);if(!Array.isArray(txs)||!txs.length)throw 0}catch(e){txs=[];
   for(let n=0;n<Math.min(100,b.tx_count);n+=25){const l=await get(`/block/${hash}/txs/${n}`);txs.push(...l.map(q=>({txid:q.txid,fee:q.fee,vsize:q.weight/4,value:q.vout.reduce((a,o)=>a+o.value,0)})))}}
  if(id===req){views(txs,b.tx_count);feeChart(txs,b.tx_count)}}catch(e){if(id===req)fail(e)}}
function feeChart(txs,total){const el=$id('fch'),l=txs.filter(q=>q.fee>0).map(q=>[q.rate??q.fee/q.vsize,q.vsize]).filter(a=>a[0]>0).sort((a,b)=>a[0]-b[0]);
 if(txs.length<total||!l.length){el.innerHTML='<p>'+(txs.length<total?'No ha llegado la lista completa de transacciones, así que no dibujo un gráfico engañoso.':'Este cofre no tiene comisiones que dibujar.')+'</p>';return}
 const W=Math.max(300,el.clientWidth),H=260,L=50,R=24,T=22,B=36,vs=l.reduce((a,q)=>a+q[1],0),hi=l[l.length-1][0],
  lo=Math.min(.1,10**Math.floor(Math.log10(l[0][0]))),top=Math.max(hi,lo*10),X=p=>+(L+p/100*(W-L-R)).toFixed(1),Y=v=>+(T+(H-T-B)*(1-Math.log(v/lo)/Math.log(top/lo))).toFixed(1),
  f=v=>v.toLocaleString(LOC(),{minimumSignificantDigits:3,maximumSignificantDigits:3}),
  txt_=(x,y,v,c,a='middle')=>`<text x="${x}" y="${y}" text-anchor="${a}" fill="${c}">${v}</text>`;
 let acc=0,svg='',i=0;const seg=l.map(([r,v])=>{const a=acc/vs*100;acc+=v;return[a,acc/vs*100,r]});
 const ticks=[top];for(let v=lo;v<top;v*=10)if(Y(v)-Y(top)>13)ticks.push(v);
 for(const v of ticks)svg+=`<path d="M${L} ${Y(v)}H${W-R}" stroke="#3a5278" stroke-dasharray="3 4"/>`+txt_(L-6,Y(v)+4,f(v),'#9aa7bb','end');
 while(i<seg.length){const c=bcol(seg[i][2]);let d=`M${X(seg[i][0])} ${Y(lo)}`;while(i<seg.length&&bcol(seg[i][2])===c){const[a,b,r]=seg[i++];d+=`L${X(a)} ${Y(r)}H${X(b)}`}svg+=`<path d="${d}V${Y(lo)}Z" fill="${c}"/>`}
 for(let p=10;p<=100;p+=10){svg+=txt_(X(p),H-19,p,'#9aa7bb');if(W<520&&p%20)continue;const v=p===100?hi:(seg.find(q=>q[1]>=p)||seg[seg.length-1])[2];
  svg+=`<circle cx="${X(p)}" cy="${Y(v)}" r="3.5" fill="#fff" stroke="#d9a441" stroke-width="2"/>`+txt_(X(p),Y(v)-9,f(v),'#fff')}
 el.innerHTML=`<svg width="${W-2}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="Comisión en sat/vB según el porcentaje de peso del bloque">${svg}${txt_((L+W-R)/2,H-4,'% del peso del bloque','#ffd479')}</svg>`}
function views(txs,total){const c=$id('tank'),k=c.getContext('2d'),info=$id('tinfo'),w=c.clientWidth||360,ht=Math.round(Math.max(300,Math.min(w*.75,innerHeight*.62))),d=devicePixelRatio||1;
 c.width=w*d;c.height=ht*d;c.style.height=ht+'px';k.scale(d,d);
 const rate=q=>q.rate??q.fee/q.vsize,note=txs.length<total?`Muestra de ${num(txs.length)} de ${num(total)} peces`:`Los ${num(total)} peces del cofre`;
 let boxes=[],run=0,sel=null;
 const map=()=>{run++;const C=Math.max(40,Math.min(100,Math.round(w/8))),cell=w/C,Rw=Math.floor(ht/cell),occ=new Uint8Array(C*Rw),u=txs.reduce((a,q)=>a+q.vsize,0)/(C*Rw*(txs.length<total?.6:.85));
  boxes=[];let p=0;k.clearRect(0,0,w,ht);
  for(const q of [...txs].sort((a,z)=>rate(z)-rate(a))){let s=Math.max(1,Math.min(Rw,Math.round(Math.sqrt(q.vsize/u)))),done=false;
   for(;s>0&&!done;s--){while(occ[p])p++;for(let i=p;i<C*Rw&&!done;i++){const X=i%C,Y=i/C|0;if(occ[i]||X+s>C||Y+s>Rw)continue;
     let free=true;for(let a=0;a<s&&free;a++)for(let z=0;z<s;z++)if(occ[i+a*C+z]){free=false;break}if(!free)continue;
     for(let a=0;a<s;a++)occ.fill(1,i+a*C,i+a*C+s);done=true;
     const B={x:X*cell,y:Y*cell,w:s*cell,h:s*cell,q};boxes.push(B);k.fillStyle=bcol(rate(q));k.fillRect(B.x+.5,B.y+.5,B.w-1,B.h-1);
     if(B.w>=18)pez(k,B.x+B.w/2,B.y+B.h/2,B.w*.62,'rgba(5,20,40,.6)',1)}}}};
 const fish=()=>{const me=++run,F_=[...txs].sort((a,z)=>z.vsize-a.vsize).slice(0,160).map((q,i)=>{const s=Math.max(12,Math.min(90,Math.sqrt(q.vsize)*1.1));return{q,s,x0:Math.random()*w,y0:20+Math.random()*(ht-40),v:(12+Math.random()*30)*(i%2?1:-1)}});
  const loop=ms=>{if(me!==run||!c.isConnected||ex.hidden)return;const T=ms/1000;k.clearRect(0,0,w,ht);
   k.fillStyle='rgba(170,230,255,.35)';for(let i=0;i<30;i++)k.fillRect((i*97)%w+Math.sin(T+i)*4,ht-((T*25+i*53)%ht),3,3);
   boxes=F_.map(f=>{const x=wr(f.x0+f.v*T,w+f.s*2)-f.s,y=f.y0+Math.sin(T*2+f.x0)*5;pez(k,x,y,f.s,bcol(rate(f.q)),Math.sign(f.v));if(f.q===sel){k.strokeStyle='#fff';k.strokeRect(x-f.s*.8,y-f.s*.4,f.s*1.4,f.s*.8)}return{x:x-f.s*.7,y:y-f.s*.35,w:f.s*1.3,h:f.s*.7,q:f.q}});
   requestAnimationFrame(loop)};requestAnimationFrame(loop)};
 const hit=e=>{const r=c.getBoundingClientRect(),px=e.clientX-r.left,py=e.clientY-r.top;return[...boxes].reverse().find(B=>px>=B.x&&px<=B.x+B.w&&py>=B.y&&py<=B.y+B.h)?.q};
 const tell=q=>{info.innerHTML=`${link('tx',q.txid,q.txid.slice(0,16)+'…')} · <b>${dec(rate(q))} sat/vB</b> · ${num(Math.ceil(q.vsize))} vB · ${btc(q.value)}`};
 c.onpointermove=e=>{if(e.pointerType==='mouse'){const q=hit(e);if(q){sel=q;tell(q)}}};
 c.onclick=e=>{const q=hit(e);if(!q)return;if(sel===q)showTx(q.txid);else{sel=q;tell(q)}};
 $id('vmap').onclick=map;$id('vfish').onclick=fish;map();info.textContent=note+'. Pasa el cursor o toca un pez; vuelve a tocarlo para abrirlo.';
 const sum=BANDS.map(()=>0);txs.forEach(q=>sum[BANDS.findIndex(z=>rate(q)<z[0])]+=q.vsize);const mx=Math.max(...sum,1),all=sum.reduce((a,v)=>a+v,0)||1;
 $id('hist').innerHTML=BANDS.map((z,i)=>sum[i]?`<div class="hb"><span>${z[1]}</span><em><i style="width:${sum[i]/mx*100}%;background:${z[2]}"></i></em><span>${dec(sum[i]/all*100)} %</span></div>`:'').join('');
 $id('top').innerHTML=[...txs].filter(q=>q.fee>0).sort((a,z)=>z.value-a.value).slice(0,8).map(q=>row('🐋 '+link('tx',q.txid,q.txid.slice(0,12)+'…'),btc(q.value))).join('')}
const coins=(l,f)=>l.slice(0,60).map(f).join('')+(l.length>60?`<p>y ${l.length-60} más</p>`:'');
const who=o=>o?.scriptpubkey_address?link('addr',o.scriptpubkey_address):'sin dirección';
async function showTx(tx,pos){const id=++req;show('<p>Pescando la transacción…</p>');
 try{const q=await get('/tx/'+tx);if(id!==req)return;const opt=u=>get(u).catch(()=>null),[sp,fam]=await Promise.all([opt('/tx/'+tx+'/outspends'),opt('/v1/cpfp/'+tx)]);if(id!==req)return;
  const st=q.status,vb=q.weight/4,cb=q.vin.some(v=>v.is_coinbase),sum=a=>a.reduce((n,o)=>n+(o?.value||0),0),yes=b=>b?'Sí':'No',
   f=n=>Number(n).toLocaleString(LOC(),{maximumFractionDigits:2}),short=h=>link('tx',h,h.slice(0,12)+'…'),
   det=(n,v)=>v?`<details><summary>${n}</summary><pre style="white-space:pre-wrap;margin:4px 0">${esc(String(v))}</pre></details>`:'',
   card=h=>`<div style="border:1px solid #33486a;border-radius:6px;padding:6px 8px;margin:6px 0">${h}</div>`,
   many=(l,g)=>l.slice(0,200).map(g).join('')+(l.length>200?`<p>y ${l.length-200} más (completas en el JSON)</p>`:''),
   text=h=>new TextDecoder().decode(new Uint8Array((h.slice(4).match(/../g)||[]).map(x=>parseInt(x,16))));
  let h=`<h2>Pez (transacción)</h2><p>${esc(q.txid)}</p>`+row('Estado',st.confirmed?'Confirmada en '+link('block',st.block_height,'cofre #'+st.block_height):'Sin confirmar (mempool)');
  if(st.confirmed)h+=row('Fecha del bloque',new Date(st.block_time*1000).toLocaleString(LOC()))+(tip?row('Confirmaciones',f(Math.max(1,tip-st.block_height+1))):'')+row('Hash del bloque',esc(st.block_hash));
  else if(pos!=null)h+=row('Bloque previsto','nº '+(pos+1));
  h+=row('Total entradas',cb?'Coinbase':btc(sum(q.vin.map(v=>v.prevout))))+row('Total salidas',btc(sum(q.vout)))+row('Comisión',btc(q.fee)+' · '+f(q.fee)+' sats')+row('Tarifa',f(q.fee/vb)+' sat/vB')
   +(fam?.effectiveFeePerVsize!=null?row('Tarifa efectiva (CPFP)',f(fam.effectiveFeePerVsize)+' sat/vB')+row('Padres / hijos',(fam.ancestors?.length||0)+' / '+(fam.descendants?.length||0)):'')
   +row('Tamaño',f(q.size)+' B · '+f(Math.ceil(vb))+' vB · '+f(q.weight)+' WU')+row('Versión / locktime',q.version+' / '+q.locktime)+(q.sigops!=null?row('Sigops',f(q.sigops)):'')
   +row('Señala RBF',yes(!cb&&q.vin.some(v=>v.sequence<0xfffffffe)))+row('SegWit',yes(q.vin.some(v=>v.witness?.length)))+row('Taproot',yes([...q.vin.map(v=>v.prevout),...q.vout].some(o=>o?.scriptpubkey_type==='v1_p2tr')));
  h+=`<h2>Entradas (${q.vin.length})</h2>`+many(q.vin,(v,i)=>card(v.is_coinbase?row('#'+i+' Coinbase','monedas nuevas')+det('Script coinbase',v.scriptsig):
    row('#'+i+' '+who(v.prevout),btc(v.prevout?.value||0))+row('Tipo',esc(v.prevout?.scriptpubkey_type||'?'))+row('Viene de',short(v.txid)+' salida '+v.vout)+row('Sequence','0x'+v.sequence.toString(16))+det('ScriptSig',v.scriptsig_asm)+det('Witness',(v.witness||[]).join('\n'))));
  h+=`<h2>Salidas (${q.vout.length})</h2>`+many(q.vout,(o,i)=>{const u=sp?.[i],op=o.scriptpubkey_type==='op_return';
    return card(row('#'+i+' '+(op?'OP_RETURN (datos)':who(o)),btc(o.value))+row('Tipo',esc(o.scriptpubkey_type||'?'))+(u&&!op?row('¿Gastada?',u.spent?'Sí, en '+short(u.txid):'No (UTXO)'):'')+det('Script',o.scriptpubkey_asm)+(op?det('Lectura como texto',text(o.scriptpubkey)):''))});
  show(h+'<h2>Datos en bruto</h2>'+det('JSON de la transacción',JSON.stringify(q,null,1))+det('JSON de CPFP',fam&&JSON.stringify(fam,null,1)))}catch(e){if(id===req)fail(e)}}
async function showAddr(a){const id=++req;if(conf.src==='core')return show('<p>Bitcoin Core no indexa direcciones. Busca por txid o número de cofre.</p>');show('<p>Buscando la wallet…</p>');
 try{const[i,l]=await Promise.all([get('/address/'+a),get(`/address/${a}/txs`)]);if(id!==req)return;const c=i.chain_stats,m=i.mempool_stats;
  const line=q=>{let n=0;q.vout.forEach(o=>{if(o.scriptpubkey_address===a)n+=o.value});q.vin.forEach(v=>{if(v.prevout?.scriptpubkey_address===a)n-=v.prevout.value});
   return row(link('tx',q.txid,q.txid.slice(0,10)+'…')+' '+(q.status.confirmed?link('block',q.status.block_height,'#'+q.status.block_height):'mempool'),(n>0?'+':'')+btc(n))};
  show(`<h2>Wallet</h2><p>${esc(a)}</p>`+row('Saldo',btc(c.funded_txo_sum-c.spent_txo_sum+m.funded_txo_sum-m.spent_txo_sum))+row('Total recibido',btc(c.funded_txo_sum))+row('Transacciones',num(c.tx_count+m.tx_count))+'<h2>Movimientos recientes</h2>'+l.map(line).join(''))}catch(e){if(id===req)fail(e)}}
const goBlock=h=>{fly(h);showBlock(h)};
async function search(s){s=s.trim().replace(/^#/,'');if(!s)return;
 if(/^\d{1,8}$/.test(s)){const h=+s;if(h>(tip??H0+CH.length-1))return show(`<p>El último cofre conocido es el #${tip??H0+CH.length-1}.</p>`);return goBlock(h)}
 if(/^[0-9a-f]{64}$/i.test(s)){s=s.toLowerCase();if(s.startsWith('00000000'))try{return goBlock((await get('/block/'+s)).height)}catch(e){return fail(e)}return showTx(s)}
 if(/^(bc1[a-z0-9]{11,87}|[13][a-km-zA-HJ-NP-Z1-9]{25,34})$/i.test(s))return showAddr(/^bc1/i.test(s)?s.toLowerCase():s);
 show('<p>Escribe un número de cofre, un txid (64 caracteres) o una dirección de wallet.</p>')}
sb.onsubmit=e=>{e.preventDefault();sq.blur();search(sq.value)};sb.onkeydown=e=>e.stopPropagation();
exx.onclick=()=>{ex.hidden=true;req++};
addEventListener('keydown',e=>{if(e.key==='Escape'&&!ex.hidden)exx.onclick()});
exb.onclick=e=>{const a=e.target.closest('a[data-k]');if(!a)return;e.preventDefault();const{k,v}=a.dataset;k==='block'?goBlock(+v):k==='tx'?showTx(v):showAddr(v)};
bk.onclick=()=>{ex.hidden=true;req++;tgt=null;Object.assign(cam,FO.all())};
cv.addEventListener('pointerup',e=>{if(!tap0||Math.hypot(e.clientX-tap0[0],e.clientY-tap0[1])>8)return;
 const x=(e.clientX-W/2)/cam.z+cam.x,y=(e.clientY-H/2)/cam.z+cam.y,i=Math.round((x-cxOf(CH[0]))/240),h=H0+i,m=8/cam.z;
 if(h<0||i>=CH.length)return;const by=i<0?SEA+2:byOf(CH[i]);
 if(Math.abs(x-chX(h))<20+m&&y>by-32-m&&y<by+4+m)showBlock(h)});
const hr=()=>get('/v1/mining/hashrate/1m').then(d=>{if(!(d.currentHashrate>0))throw 0;NHR=d.currentHashrate})
 .catch(()=>get('/v1/blocks').then(b=>{NHR=b[0].difficulty*2**32/600}).catch(()=>{})); // respaldo: estimación por dificultad
hr();setInterval(hr,120000);
get('/blocks/tip/height').then(n=>{tip=n;H0=n-CH.length+1}).catch(()=>{});
setInterval(()=>get('/blocks/tip/height').then(n=>tip=n).catch(()=>{}),60000);
// ---------- modo real
const RT={gen:0,timer:0,anim:0};
document.body.insertAdjacentHTML('beforeend',`<div id="src" hidden role="dialog" aria-label="Fuente de datos" style="position:fixed;z-index:40;left:50%;top:50%;transform:translate(-50%,-50%);width:min(340px,calc(100% - 24px));max-height:90%;overflow:auto;box-sizing:border-box;padding:14px;background:#0a1220;color:#e8eef8;border:2px solid #d9a441;border-radius:8px;font:12px/1.5 'Courier New',monospace">
<b>Fuente del modo real</b><p><label><input type="radio" name="s" value="core"> Bitcoin Core directo (mi nodo)</label><br><label><input type="radio" name="s" value="mempool"> mempool.space (datos públicos)</label><br><label><input type="radio" name="s" value="bitview"> bitview.space (BRK público, sin nodo)</label><br><label><input type="radio" name="s" value="brk"> Bitcoin Research Kit (mi nodo)</label></p>
<label>Dirección de BRK<input id="surl" inputmode="url" style="width:100%;box-sizing:border-box;font-size:16px"></label><p>En el mismo equipo: http://localhost:3110 (con Docker, 7070). Desde el móvil: la IP del equipo, y BRK arrancado con --serverbind 0.0.0.0 (solo en tu red local).</p>
<details id="cnote"><summary>Configuración de Bitcoin Core (Windows)</summary>
<p>1. En bitcoin.conf (Bitcoin-Qt: Configuración → Opciones → Abrir archivo de configuración) añade:</p>
<pre>server=1
txindex=1
rpcbind=127.0.0.1
rpcallowip=127.0.0.1
txospenderindex=1</pre>
<p>No pongas rpcuser ni rpcpassword: el puente usa el archivo .cookie. txindex exige un nodo sin poda; con poda, quita txindex y txospenderindex.</p>
<p>2. Reinicia Bitcoin Core y espera a que termine de indexar.</p>
<p>3. Haz doble clic en pentagono240.bat (lleva dentro la página y el puente) y usa la página que se abre en http://localhost:8400.</p></details>
<button id="sgo">Conectar</button> <button id="ssim">Simulado</button> <button id="sx">Cerrar</button></div>`);
const box=$id('src'),wait=m=>{datawait.innerHTML='<b>MODO REAL</b><span>'+m+'</span>';datawait.classList.add('on')};
const simBands=BANDS.map(b=>[...b]),setBands=a=>{BANDS.splice(0,BANDS.length,...a.map(b=>[...b]));if(ATL.length)atlas()};
let rfSec=10;try{rfSec=+localStorage.getItem('barco-recarga')||10}catch(e){}
document.body.insertAdjacentHTML('beforeend','<button id="rf" hidden style="position:fixed;z-index:32;right:8px;bottom:calc(104px + env(safe-area-inset-bottom,0px))"></button>');
const rf=$id('rf'),rfText=()=>rf.textContent='⟳ Recarga: '+rfSec+' s';rfText();
rf.onclick=()=>{rfSec={5:10,10:20,20:60}[rfSec]||5;RT.next=Date.now()+rfSec*1000;rfText();try{localStorage.setItem('barco-recarga',rfSec)}catch(e){}};
function stop(){RT.gen++;RT.blk=[];RT.dirty=new Set;RT.due=new Set;RT.fresh=new Set;RT.j=0;RT.known=new Map;rf.hidden=true;RT.replay=RP=RT.done=0;clearInterval(RT.painter);setBands(simBands);qsp=.6;IT.clear();pbEl.hidden=pbb.hidden=true;clearInterval(RT.ping);clearTimeout(RT.timer);RT.ws?.close();RT.live=RT.ws=RT.tpl=RT.pb=RT.b=RT.err=null;RT.sig='';RT.anim=0}
function enterReal(){stop();if(dataMode==='sim')RT.sim={q:QTX.slice(),ch:CH.map(c=>({...c})),t,cn,capN,thrown,sel:SEL}; // copias: el modo real mueve los cofres
 modeSet('real');dmt.textContent=conf.src==='core'?'REAL · CORE':conf.src==='brk'?'REAL · BRK':conf.src==='bitview'?'REAL · BITVIEW':'REAL · MEMPOOL';
 QTX.length=P.length=MF.length=0;SEL=[];cp=0;goal=null;rideT=null;t=CH[CH.length-1].born+CYC;tip=null;API=base()+'/api';
 if(!ATL.length)init();Q=[];BL=Array.from({length:BN},()=>[]);nextW=1e12;seen=capN;
 wait('Loading… conectando con '+esc(base())+'…');
 if(conf.src==='mempool')openWS();
 setBands([[.15,'<0.15','#7466a8'],[.3,'0.15-0.3','#5a6ee6'],[.5,'0.3-0.5','#3590f2'],[.75,'0.5-0.75','#22b6e8'],[1,'0.75-1','#1fd3c4'],[1.5,'1-1.5','#27c985'],[2,'1.5-2','#55c944'],[3,'2-3','#a6da35'],[5,'3-5','#ebe03a'],[8,'5-8','#fab72a'],[12,'8-12','#f8842a'],[20,'12-20','#f05033'],[50,'20-50','#e32a6c'],[1e9,'50+','#d952e0']]);rf.hidden=false;RT.next=Date.now()+rfSec*1000;RT.t0=Date.now();qsp=1e9;gT=-99;ghost=[];RT.painter=setInterval(paint,700);pbb.hidden=false;poll(RT.gen)}
function openWS(){const w=RT.ws=new WebSocket('wss://mempool.space/api/v1/ws'),track=i=>w.readyState===1&&w.send('{"track-mempool-block":'+i+'}');let j=0;const missing=()=>{const n=RT.pb?.length||8;for(let i=0;i<n;i++)if(!RT.blk[i])return i};
 w.onopen=()=>{w.send('{"action":"want","data":["mempool-blocks","blocks"]}');track(0);clearInterval(RT.ping);
  let c=0;RT.ping=setInterval(()=>{if(w.readyState!==1)return;const n=RT.pb?.length||8,m=missing();c++;
   if(m!=null)track(m);if(c%5===0)w.send('{"action":"ping"}')},4000)};
 w.onmessage=e=>{if(w!==RT.ws)return;const d=JSON.parse(e.data),p=d['projected-block-transactions'];
  if(d['mempool-blocks']&&RT.b)RT.pb=d['mempool-blocks'];
  if(d.block)poll(RT.gen);
  if(!p)return;const i=p.index||0,tx=a=>({txid:a[0],fee:a[1],vsize:a[2],value:a[3],rate:a[4]});
  if(p.blockTransactions){RT.live=true;setBlk(i,p.blockTransactions.map(tx));const m=missing();if(m!=null)track(m);else if(i)track(0)}
  else if(p.delta&&RT.blk[i]){const M=new Map(RT.blk[i].map(x=>[x.txid,x]));p.delta.removed.forEach(id=>M.delete(id));p.delta.added.forEach(a=>M.set(a[0],tx(a)));p.delta.changed?.forEach(c=>{const o=M.get(c[0]);if(o)M.set(c[0],{...o,rate:c[1]})});setBlk(i,[...M.values()])}}}
function leaveReal(){const o=RT.sim;stop();UT.at=-9;if(dataMode==='sim')return;modeSet('sim');
 QTX.length=CH.length=0;QTX.push(...o.q);CH.push(...o.ch);t=lastT=o.t;cn=o.cn;capN=o.capN;thrown=o.thrown;SEL=o.sel;rideT=null;Q=[];init();nextW=t+3;seen=capN}
async function template(gen){if(Date.now()-(RT.tpl||0)<30000&&RT.blk[0])return;RT.tpl=Date.now();
 const r=await get('/v1/mempool/block-template');if(gen!==RT.gen||!r.transactions)return;
 setBlk(0,r.transactions.map(x=>{const vsize=Math.ceil(x.weight/4);return{txid:x.txid,fee:x.fee,vsize,rate:x.fee/vsize,value:x.vout.reduce((a,v)=>a+v.value,0)}}))}
async function poll(gen){clearTimeout(RT.timer);const brk=conf.src!=='mempool',pub=conf.src==='bitview';
 try{const[pb,bl]=await Promise.all([get('/v1/fees/mempool-blocks'),get('/v1/blocks')]);
  if(pub)await template(gen).catch(()=>{});
  if(brk){const n=pb.length,j=n>1?1+(RT.j=((RT.j||0)+1)%(n-1)):0,miss=[...pb.keys()].filter(i=>i&&!RT.blk[i]),want=pub?(miss.length?miss:j?[j]:[]):RT.blk.length?[0,j]:[...pb.keys()];
   await Promise.all(want.map(i=>get('/mempool-blocks/'+i).then(r=>{if(gen===RT.gen)setBlk(i,r.transactions)}).catch(()=>i?0:template(gen).catch(()=>{}))))}
  const sync=brk?await get('/server/sync').catch(()=>null):null;
  if(gen!==RT.gen)return;
  if(!brk&&RT.ws?.readyState===3)openWS();
  const h=bl[0].height;tip=h;RT.b=bl[0];RT.pb=pb;RT.behind=sync?.blocks_behind;RT.err=false;RT.at=new Date().toLocaleTimeString(LOC());
  const x=bl[0].extras;if(RT.uh!==h&&x?.totalInputs!=null){RT.uh=h;if(!RP)utApply(UT.n,x,h)}
  if(!RT.replay)H0=(RT.done===h?h:h-1)-CH.length+1;
  datawait.classList.remove('on')}
 catch(e){if(gen!==RT.gen)return;RT.err=true;if(!RT.b)wait('No hay respuesta de '+esc(base())+'. Reintentando…')}
 if(gen===RT.gen)RT.timer=setTimeout(poll,pub?10000:conf.src==='core'?15000:brk?5000:20000,gen)}
const feeClass=r=>BANDS.findIndex(b=>r<b[0]),rateOf=x=>x.rate||x.fee/x.vsize;
// cada bloque real es una rejilla de 300 px: el área de cada tx es proporcional a sus vB
// 1 MvB = 300×900 px, repartidos en tiras sin huecos: el área de cada tx es exactamente proporcional a sus vB
const AREA=300*900/MVB,STRIP=24;
const sumA=r=>r.reduce((a,f)=>a+f.a,0),stripH=r=>Math.max(STRIP,Math.sqrt(r.reduce((a,f)=>Math.max(a,f.a),0)/1.8)),load=r=>sumA(r)/(stripH(r)*300);
// reparte una tira en columnas buscando que cada hueco tenga la forma de su dibujo
function lay(row,y,last){const H=Math.max(sumA(row)/300,last?stripH(row):0),cols=[];
 const bad=c=>{const w=sumA(c)/H;let m=1;for(const f of c){const q=w*w/(f.a*f.ar);m=Math.max(m,q,1/q)}return m};
 let c=[];for(const f of [...row].sort((a,b)=>b.c-a.c||b.a-a.a)){if(c.length&&bad([...c,f])>bad(c)){cols.push(c);c=[]}c.push(f)}
 cols.push(c);
 for(let i=cols.length-1;i>0;i--)if(bad(cols[i])>2){const m=[...cols[i-1],...cols[i]];if(bad(m)<bad(cols[i]))cols.splice(i-1,2,m)}
 let x=0;for(const col of cols){const w=sumA(col)/H;let yy=y;for(const f of col){f.x=x;f.y=yy;f.sw=w;f.sh=f.a/w;yy+=f.sh}x+=w}
 return H}
function mkTx(x){const vb=x.vsize,r=rateOf(x);let k=SP.findIndex(q=>vb<q[2]);if(k<0)k=7;
 return{vb,kind:k,a:vb*AREA,ar:ATL[k*40].width/ATL[k*40].height,r,c:feeClass(r),txid:x.txid,ph:Math.random()*9}}
function bandsOf(txs,prev){if(!txs.length)return[];
 const old=new Map(prev?.block&&prev.list[0].txid?prev.list.map(f=>[f.txid,f]):[]),ids=new Set(txs.map(x=>x.txid));
 const keep=old.size>0&&txs.filter(x=>old.has(x.txid)).length>txs.length/2;
 let rows=[];const add=[];
 for(const x of txs){const o=keep&&old.get(x.txid);if(o){o.r=rateOf(x);o.c=feeClass(o.r);o.ox=o.x;o.oy=o.y;o.ow=o.sw;o.oh=o.sh}else add.push(mkTx(x))}
 if(!keep){let cur=[];for(const f of add){cur.push(f);if(load(cur)>=1){rows.push(cur);cur=[]}}if(cur.length)rows.push(cur)}
 else{rows=prev.rows.map(r=>r.filter(f=>ids.has(f.txid))).filter(r=>r.length);
  for(const f of add){let i=rows.findIndex(r=>r[r.length-1].r<=f.r);if(i<0)i=Math.max(0,rows.length-1);
   const row=rows[i]||(rows[i]=[]),j=row.findIndex(q=>q.r<f.r);row.splice(j<0?row.length:j,0,f)}
  // solo se rehacen las tiras que se llenan o se vacían demasiado
  for(let i=0;i<rows.length;i++){const row=rows[i],rest=[];while(row.length>1&&load(row)>1.3)rest.unshift(row.pop());
   const nx=rows[i+1];
   if(rest.length){if(nx&&load([...rest,...nx])<=1.3)nx.unshift(...rest);else rows.splice(i+1,0,rest)}
   else if(nx&&load(row)<.7&&load([...row,...nx])<=1.6)rows.splice(i,2,[...row,...nx])}}
 let y=0;rows.forEach((r,i)=>y+=lay(r,y,i==rows.length-1));
 const list=rows.flat(),fresh=new Set(add),vt=list.reduce((a,f)=>a+f.vb,0);
 for(const f of list)f.mv=!keep?0:fresh.has(f)?2:Math.abs(f.x-f.ox)+Math.abs(f.y-f.oy)+Math.abs(f.sw-f.ow)+Math.abs(f.sh-f.oh)>.4?1:0;
 const r=list[list.length>>1].r;return[{block:1,rows,list,add:keep?add:[],gone:keep?prev.list.filter(f=>!ids.has(f.txid)):[],anim:keep,
  fee:r,h:y,vb:vt,band:feeClass(r),b:null,born:-9,hi:-9,img:null}]}
// margen transparente entre huecos para que los peces no se toquen
const gap=(w,h)=>Math.min(.7,Math.min(w,h)*.11);
function tint(f,X,Y,w,h){const m=gap(w,h),al=g.globalAlpha;g.globalAlpha=al*.17;g.fillStyle=BANDS[f.c][2];g.fillRect(X+m,Y+m,w-2*m,h-2*m);g.globalAlpha=al}
function fish(f,X,Y,sw,sh){const n=(f.kind>3?Math.floor(Date.now()/1000*1.2+f.ph):Math.floor(f.ph))&1,img=ATL[f.kind*40+f.c*2+n],ar=img.width/img.height,m=gap(sw,sh)*1.4;
 let w=sw-2*m,h=sh-2*m;w=Math.min(w,h*ar*1.35);h=Math.min(h,w/ar*1.35);g.drawImage(img,X+(sw-w)/2,Y+(sh-h)/2,w,h)}
// animación: 1) salen las que ya no están 2) las demás se apartan 3) las nuevas aparecen en su hueco
function drawBlock(s,x,y){const age=Date.now()-s.t0;
 if(s.anim&&age>2700){s.anim=false;s.img=null;s.gone=[]}
 const still=f=>!s.anim||!f.mv,T=(f,px,py)=>tint(f,px+f.x,py+f.y,f.sw,f.sh),F=(f,px,py)=>fish(f,px+f.x,py+f.y,f.sw,f.sh),both=(f,...r)=>{tint(f,...r);fish(f,...r)};
 if(cam.z>1.5){const l=cam.x-W/2/cam.z,r=cam.x+W/2/cam.z,a=cam.y-H/2/cam.z,b=cam.y+H/2/cam.z;R(x,y,300,s.h,'#051222');
  for(const f of s.list)if(still(f)&&x+f.x<r&&x+f.x+f.sw>l&&y+f.y<b&&y+f.y+f.sh>a){T(f,x,y);F(f,x,y)}}
 else{if(!s.img){const e=s.img=document.createElement('canvas'),g0=g;e.width=750;e.height=Math.ceil(s.h*2.5);g=e.getContext('2d');g.scale(2.5,2.5);
    R(0,0,300,s.h,'#051222');for(const f of s.list)if(still(f)){T(f,0,0);if(f.kind<4)F(f,0,0)}g=g0}
  g.drawImage(s.img,x,y,300,s.img.height/2.5);for(const f of s.list)if(f.kind>3&&still(f))F(f,x,y)}
 if(s.anim){const out=1-cl(age/450,0,1),al=g.globalAlpha;
  if(out){g.globalAlpha=al*out;for(const f of s.gone){T(f,x,y);F(f,x,y)}g.globalAlpha=al}
  const e=ez(cl((age-450)/850,0,1)),mix_=(a,b)=>a+(b-a)*e;
  for(const f of s.list)if(f.mv==1)both(f,x+mix_(f.ox,f.x),y+mix_(f.oy,f.y),mix_(f.ow,f.sw),mix_(f.oh,f.sh));
  s.add.forEach((f,i)=>{const k=ez(cl((age-1350-i/s.add.length*700)/600,0,1));if(k)both(f,x+f.x+f.sw*(1-k)/2,y+f.y+f.sh*(1-k)/2,f.sw*k,f.sh*k)});
  if(s.nN&&age<1500)for(let j=0;j<8;j++){const k=cl(age/1100-j*.05,0,1);if(k>0&&k<1)disc(x+310-160*k,y-52+46*k+Math.sin(j*2+k*9)*3,2,'#cfe8ff')}}
 if(s.nN&&age>1350&&age<7000){g.strokeStyle='#fff';g.lineWidth=1/cam.z;for(const f of s.list)if(f.nw)g.strokeRect(x+f.x,y+f.y,f.sw,f.sh)}}
function placeCol(i,txs){Q=Q.filter(s=>!BL[i].includes(s));let y=SY;
 BL[i]=bandsOf([...txs].sort((a,b)=>rateOf(b)-rateOf(a)),BL[i][0]);
 const m0=BL[i][0];if(m0){let n=0;for(const f of m0.list){f.nw=m0.anim&&f.mv==2&&RT.fresh.delete(f.txid);if(f.nw)n++}m0.nN=n;m0.t0=Date.now()}
 for(const m of BL[i]){m.b=i;m.x=m.gx=BUX[i]-150;m.y=m.gy=y;y+=m.h;Q.push(m)}}
// el resto de la mempool (último bloque previsto) sigue en las boyas 8 a 10
// sin tx inventadas: cada columna queda vacía hasta que llega su lista real; aquí se piden todas
async function fill(gen){if(RT.busy===gen||!RT.pb)return;RT.busy=gen;RT.lerr=0;
 for(let i=0;i<RT.pb.length&&gen===RT.gen;i++){if(RT.blk[i])continue;
  try{const q=await get('/mempool-blocks/'+i);if(gen===RT.gen)setBlk(i,q.transactions)}
  catch(e){RT.lerr=1;if(!i)await template(gen).catch(()=>{})}}
 setTimeout(()=>{if(RT.busy===gen)RT.busy=0},3000)}
// un «Loading» en el centro de cada espacio de bloque sin lista; desaparece al representarse
function loading(){const pb=RT.pb;if(dataMode==='sim'||!pb?.length)return;
 const late=Date.now()-RT.t0>45000,hold=RT.replay&&t%CYC<4,h=Math.max(...BL.map(c=>c.reduce((a,m)=>a+m.h,0)))||500;
 g.font='700 11px "Courier New",monospace';g.textAlign='center';
 for(let i=0;i<BN;i++){const j=Math.min(i,pb.length-1);
  if(BL[i].length||pb[j].blockVSize-(i-j)*MVB<=0||RT.blk[j]&&(!RT.dirty.has(j)||!i&&hold))continue;
  const[x,top]=sc(BUX[i],SY),y=(Math.max(top,0)+Math.min(sc(0,SY+h)[1],H))/2;
  if(x<-40||x>W+40||top>H)continue;
  const off=late&&!RT.blk[j],m=off?'sin datos':'Loading'+'.'.repeat(1+Math.floor(Date.now()/400)%3);
  g.fillStyle='rgba(6,10,24,.8)';g.fillRect(x-38,y-13,76,20);g.fillStyle=off?'#8d97a6':'#ffd23f';g.fillText(m,x,y+1,72)}
 g.textAlign='left'}
function paint(){const b=RT.b,pb=RT.pb;if(!b||!pb?.length)return;
 if(RT.done!==b.height&&!RT.replay&&Date.now()-RT.t0>7000){RT.done=b.height;replay(b)}
 const hold=RT.replay&&t%CYC<4;
 for(let i=0;i<BN;i++){if(BL[i].length||(!i&&hold))continue;const j=Math.min(i,pb.length-1),left=pb[j].blockVSize-(i-j)*MVB;if(left<=0)continue;
  if(RT.blk[j]&&!i)RT.dirty.add(0)}
 if(conf.src!=='mempool'&&[...pb.keys()].some(i=>!RT.blk[i]))fill(RT.gen); // mempool.space: solo WebSocket, no tiene consulta por bloque
 if(Date.now()>=RT.next){RT.next=Date.now()+rfSec*1000;RT.due=new Set(RT.dirty);
  if(conf.src==='mempool'&&RT.ws?.readyState===1&&pb.length>1)RT.ws.send('{"track-mempool-block":'+(1+RT.j++%(pb.length-1))+'}')}
 // la primera carga real entra al momento; los cambios, en cada recarga
 const i=[...RT.dirty].find(i=>(RT.due.has(i)||!BL[i][0]?.list[0]?.txid)&&(i||!hold));if(i==null)return;RT.dirty.delete(i);RT.due.delete(i);
 if(i<7){placeCol(i,RT.blk[i]);return}
 let k=7,v=0,part=[];for(const x of RT.blk[7]){part.push(x);v+=x.vsize;if(v>=MVB){placeCol(k++,part);part=[];v=0;if(k>=BN)return}}placeCol(k,part)}
function setBlk(i,l){const old=RT.blk[i];if(old&&RT.known.size<=2e5)for(const x of l)if(!RT.known.has(x.txid))RT.fresh.add(x.txid);RT.blk[i]=l;RT.dirty.add(i);if(RT.known.size>2e5)RT.known.clear();for(const x of l)RT.known.set(x.txid,x);
 if(i)return;pbUp(new Map(l.map(x=>[x.txid,x])));}
// bloque minado: se captura, sube al barco y recorre todo el ciclo
async function replay(b){const gen=RT.gen;let txs=[];
 try{txs=await get('/v1/block/'+b.id+'/summary')}catch(e){try{txs=(await get('/block/'+b.id+'/txids')).map(id=>RT.known.get(id)).filter(Boolean)}catch(e2){}}
 if(gen!==RT.gen||!txs.length)return;
 RT.rb=b;RT.n=txs.length;placeCol(0,txs);QTX.length=0;
 let v=0;const step=Math.max(1,txs.length/24|0);
 txs.forEach((x,i)=>{if(i%step||v+x.vsize>CAP)return;v+=x.vsize;const f=mkq(1144+Math.random()*96,null,x.vsize,rateOf(x));f.txid=x.txid;f.ap=1;QTX.push(f)});
 const k=Math.ceil(t/CYC)+1;t=lastT=k*CYC+.01;CH.forEach((c,j)=>{c.born=t-19.5-(CH.length-1-j)*CYC;c.L=c.sp=1});
 H0=b.height-CH.length;rideT=null;RT.replay=RP=1}
function realTick(dt){const now=Date.now()/1000,k=Math.min(1,dt);
 if(RT.replay){const h=Math.min(dt,.05),b=RT.rb,x=b.extras||{};t+=h;if(t%CYC<T_DROP-4.5)CH.forEach(c=>c.born+=h);upd(h);
  if(VAULT[0]?.n===cn&&x.totalFees!=null)VAULT[0].fees=(x.totalFees/1e8).toFixed(4).replace('.',',');
  if(UT.n===cn&&x.totalInputs){UT.in=x.totalInputs;UT.out=x.totalOutputs}
  if(t%CYC>CYC-.3){RT.replay=RP=0;SEL=[];QTX.length=P.length=MF.length=0;cp=0;H0=b.height-CH.length+1;RT.blk[0]&&RT.dirty.add(0)}
  return}
 const h=Math.min(dt,.05);t+=h;tug+=h;if(rideT!=null)rideT+=h;CH.forEach(c=>c.born+=h);flux=Math.max(0,flux-h*1.1);
 const adv=Math.min(19.5-(t-CH[CH.length-1].born),h*6);if(adv>0)CH.forEach(c=>c.born-=adv);shk=0;ambient(h);
 for(let i=QTX.length-1;i>=0;i--){const f=QTX[i];f.life-=dt;f.ap=Math.min(1,f.ap+dt,f.life);if(f.life<=0){QTX.splice(i,1);continue}
  f.x+=(f.hx-f.x)*k;f.y+=(f.hy+Math.sin(now+f.ph)*12-f.y)*k}}
function realHud(){const b=RT.b,pb=RT.pb;if(!b||!pb)return;
 const all=pb.reduce((a,x)=>a+x.nTx,0),drawn=BL.reduce((a,c)=>a+c.reduce((z,m)=>z+m.list.length,0),0);
 const L=[RP?'REPASO DEL BLOQUE #'+RT.rb.height+' · '+(RT.rb.extras?.pool?.name||'')+' · '+num(RT.rb.tx_count||RT.n)+' tx':'ESPERANDO EL BLOQUE #'+(b.height+1),
  'mempool '+num(all)+' tx · dibujadas '+num(drawn)+' · listas '+RT.blk.slice(0,pb.length).filter(Boolean).length+'/'+pb.length,
  RT.err?'SIN CONEXIÓN · datos de las '+RT.at:RT.behind>0?(conf.src==='core'?'Core':'BRK')+' sincronizando: faltan '+RT.behind:conf.src==='mempool'&&RT.ws?.readyState!==1?'sin WebSocket con mempool.space':'consultado '+RT.at+' · repinta en '+Math.max(0,Math.ceil((RT.next-Date.now())/1000))+' s'];
 const w=Math.min(W-16,380),y=RP?154:116;g.fillStyle='rgba(6,10,24,.85)';g.fillRect((W-w)/2,y,w,48);g.textAlign='center';g.font='700 11px "Courier New",monospace';
 L.forEach((l,i)=>{g.fillStyle=i?'#fff':'#8dffd0';g.fillText(l,W/2,y+14+i*14,w-12)});g.textAlign='left'}
function fishAt(x,y,tol){let best=null,bd=tol;
 for(const f of QTX)if(f.txid&&f.ap>0){const d=Math.hypot(x-f.x,y-f.y-Math.sin(Date.now()/600+f.ph)*4)-12;if(d<=bd){bd=Math.max(0,d);best={f}}}
 for(let i=0;i<BN;i++)for(const m of BL[i]){const dx=x-m.x-Math.sin(t*.5+m.y*.012)*1.6,dy=y-m.y;if(dx<-tol||dx>300+tol||dy<-tol||dy>m.h+tol)continue;
  for(const f of m.list){const w=f.sw||f.w*FW,h=f.sh||f.h*FH,d=Math.hypot(Math.max(f.x-dx,0,dx-f.x-w),Math.max(f.y-dy,0,dy-f.y-h));if(d<=bd){bd=d;best={f,i}}}}
 return best}
cv.addEventListener('pointerup',e=>{if(dataMode==='sim'||cam.z<.2||!tap0||Math.hypot(e.clientX-tap0[0],e.clientY-tap0[1])>8)return;
 const hit=fishAt((e.clientX-W/2)/cam.z+cam.x,(e.clientY-H/2)/cam.z+cam.y,(e.pointerType==='mouse'?6:16)/cam.z);if(!hit)return;
 if(hit.f.txid)return showTx(hit.f.txid,hit.i);
});
dm.onclick=()=>{box.hidden=false;$id('surl').value=conf.url;box.querySelector(`[value=${['core','brk','bitview'].includes(conf.src)?conf.src:'mempool'}]`).checked=true;hide()};
$id('sx').onclick=()=>box.hidden=true;
$id('ssim').onclick=()=>{box.hidden=true;leaveReal();API=base()+'/api'};
$id('sgo').onclick=()=>{if(box.querySelector('[name=s]:checked').value==='core'&&!['localhost','127.0.0.1'].includes(location.hostname)){$id('cnote').open=true;return}
 conf={src:box.querySelector('[name=s]:checked').value,url:$id('surl').value.trim().replace(/\/+$/,'').replace(/\/api$/,'')||'http://localhost:3110'};
 if(!/^https?:\/\//.test(conf.url))conf.url='http://'+conf.url;
 try{localStorage.setItem('barco-fuente',JSON.stringify(conf))}catch(e){}box.hidden=true;ex.hidden=true;enterReal()};
// ---------- próximo bloque completo
document.body.insertAdjacentHTML('beforeend',`<style>#pb{position:fixed;inset:0;z-index:35;display:flex;flex-direction:column;align-items:center;gap:6px;padding:calc(8px + env(safe-area-inset-top,0px)) 8px 8px;box-sizing:border-box;overflow:auto;background:#050b16;color:#e8eef8;font:12px/1.4 'Courier New',monospace;text-align:center}#pb[hidden],#pbb[hidden]{display:none}#pbb{position:fixed;z-index:32;right:8px;bottom:calc(56px + env(safe-area-inset-bottom,0px))}#pbc{width:min(96vw,72vh);height:min(96vw,72vh);flex:none;border:2px solid #d9a441}</style><button id="pbb" hidden>▦ Próximo bloque</button><div id="pb" hidden role="dialog" aria-label="Próximo bloque"><div><b>Próximo bloque previsto</b> <button id="pbx">Ver el barco</button></div><div id="pbs"></div><canvas id="pbc"></canvas><div id="pbi">Toca un cuadro; tócalo otra vez para abrirlo</div></div>`);
const pbEl=$id('pb'),pbb=$id('pbb'),pbc=$id('pbc'),pk=pbc.getContext('2d'),G=84,IT=new Map;let rows=G,sel=null,chg='esperando la plantilla',pbt=0,pbraf=0;
const feeCol=r=>{const l=Math.max(-1,Math.min(2.7,Math.log10(r||.1))),S=[[-1,140],[0,105],[1,55],[1.5,28],[2,0],[2.7,-75]];let i=1;while(S[i][0]<l)i++;const[a,b]=[S[i-1],S[i]];return`hsl(${(b[1]-a[1])*(l-a[0])/(b[0]-a[0])+a[1]+360},62%,46%)`};
function pbUp(M){let add=0,del=0;
 for(const[id,o]of IT)if(!o.out&&!M.has(id)){o.out=1;o.tx=o.x+G*.5;del++;if(pbEl.hidden)IT.delete(id)}
 for(const x of M.values()){const rate=x.rate||x.fee/x.vsize,q={id:x.txid,rate,v:x.vsize,col:feeCol(rate),s:Math.min(G,Math.max(1,Math.round(Math.sqrt(x.vsize*G*G*.9/1e6))))},o=IT.get(x.txid);
  if(o&&!o.out)Object.assign(o,q);else{IT.set(x.txid,{...q,a:0,fresh:1});add++}}
 pack();chg='+'+add+' entran · −'+del+' salen';pbt=Date.now()}
// gravedad: cada tx conserva su orden y cae al primer hueco libre
function pack(){const occ=[];let first=0,top=G;
 const free=(x,y,n)=>{for(let r=y;r<y+n;r++)if(occ[r])for(let j=x;j<x+n;j++)if(occ[r][j])return false;return true};
 [...IT.values()].filter(o=>!o.out).sort((a,b)=>a.fresh-b.fresh||(a.fresh?b.rate-a.rate:a.ty-b.ty||a.tx-b.tx)).forEach(o=>{let y=first,x=-1;
  for(;;){for(let i=0;i<=G-o.s;i++)if(free(i,y,o.s)){x=i;break}if(x>=0)break;y++}
  for(let r=y;r<y+o.s;r++)(occ[r]||=new Uint8Array(G)).fill(1,x,x+o.s);
  while(occ[first]?.every(v=>v))first++;top=Math.max(top,y+o.s);o.tx=x;o.ty=y});
 rows=top;for(const o of IT.values())if(o.fresh){o.fresh=0;o.x=o.tx;o.y=rows+2+Math.random()*25}}
const geo=o=>{const w=pbc.clientWidth,c=w/rows;return[(w-G*c)/2+o.x*c,w-(o.y+o.s)*c,o.s*c]};
function pbDraw(){if(pbEl.hidden){pbraf=0;return}
 const w=pbc.clientWidth,d=devicePixelRatio||1;if(pbc.width!==Math.round(w*d))pbc.width=pbc.height=Math.round(w*d);
 pk.setTransform(d,0,0,d,0,0);pk.clearRect(0,0,w,w);let n=0,v=0;
 for(const[id,o]of IT){o.x+=(o.tx-o.x)*.07;o.y+=((o.out?o.y:o.ty)-o.y)*.07;o.a+=((o.out?0:1)-o.a)*.06;
  if(o.out){if(o.a<.03){IT.delete(id);continue}}else{n++;v+=o.v}
  const[X,Y,z]=geo(o),m=z-Math.min(1,z*.18);pk.globalAlpha=o.a;pk.fillStyle=o===sel?'#fff':o.col;pk.fillRect(X,Y,m,m);
  if(z>=15)pez(pk,X+z/2,Y+z/2,z*.6,'rgba(5,20,40,.55)',1)}
 pk.globalAlpha=1;const med=RT.pb?.[0]?.medianFee;
 const st=conf.src==='core'?'Bitcoin Core local, cada 15 s':conf.src==='brk'?'BRK local, cada 5 s':conf.src==='bitview'?'bitview.space, cada 10 s':RT.live&&RT.ws?.readyState===1?'mempool.space en vivo':'sin WebSocket con mempool.space';
 const txt_=`${num(n)} tx · ${dec(v/1e6)} MvB${med?' · mediana '+dec(med)+' sat/vB':''}<br>${st} · ${chg}${pbt?' · hace '+Math.round((Date.now()-pbt)/1000)+' s':''}`;
 if(txt_!==RT.pbs)$id('pbs').innerHTML=RT.pbs=txt_;
 pbraf=requestAnimationFrame(pbDraw)}
function pbOpen(){pbEl.hidden=false;pbb.hidden=false;RT.pbs='';if(!pbraf)pbraf=requestAnimationFrame(pbDraw)}
pbb.onclick=pbOpen;$id('pbx').onclick=()=>pbEl.hidden=true;
pbc.onclick=e=>{const r=pbc.getBoundingClientRect(),px=e.clientX-r.left-2,py=e.clientY-r.top-2;
 const o=[...IT.values()].find(o=>{const[X,Y,z]=geo(o);return!o.out&&px>=X&&px<X+z&&py>=Y&&py<Y+z});if(!o)return;
 if(o===sel){pbEl.hidden=true;showTx(o.id)}else{sel=o;$id('pbi').textContent=o.id.slice(0,16)+'… · '+dec(o.rate)+' sat/vB · '+num(Math.ceil(o.v))+' vB'}};
</script><style>
#uxp{position:fixed;inset:0;z-index:60;overflow:auto;background:#0b1120;color:#e9e3d0;font:12.5px/1.45 "Courier New",monospace;padding:0 10px calc(24px + env(safe-area-inset-bottom,0px));box-sizing:border-box;overscroll-behavior:contain;color-scheme:dark}
#uxp[hidden],#uxp [hidden]{display:none!important}
#uxp *{box-sizing:border-box}
#uxp .wrap{max-width:1320px;margin:auto}
#uxp header{position:sticky;top:0;z-index:5;display:flex;align-items:center;gap:10px;flex-wrap:wrap;padding:calc(8px + env(safe-area-inset-top,0px)) 0 8px;background:#0b1120;border-bottom:2px solid #b8862e}
#uxp header h2{margin:0;font-size:16px;color:#ffe08a}
#uxs{flex:1;min-width:120px;color:#9aa3b8;font-size:11.5px}
#uxp button,#uxp select,#uxp input[type=date]{font:700 12px "Courier New",monospace;background:#151f36;color:#e9e3d0;border:1px solid #33436a;border-radius:5px;padding:6px 9px;min-height:30px}
#uxp button{cursor:pointer}
#uxp button:hover{border-color:#e0b64a}
#uxp button:disabled,#uxp select:disabled{opacity:.4;cursor:default}
#uxp button[aria-pressed=true]{background:#2c2615;border-color:#e0b64a;color:#ffe08a}
#uxp .uxbar{display:flex;flex-wrap:wrap;gap:8px 18px;padding:8px 0;align-items:center}
#uxp .g{display:flex;flex-wrap:wrap;gap:3px;align-items:center;max-width:100%}#uxp select{max-width:100%}
#uxp .g>b{color:#9aa3b8;font-size:10.5px;text-transform:uppercase;letter-spacing:.8px;margin-right:4px}
#uxp .card{background:#0f1626;border:1px solid #26324d;border-radius:8px;padding:10px 12px;margin:10px 0;min-width:0}
#uxp h3{margin:2px 0 8px;color:#ffe08a;font-size:13.5px}
#uxp p{margin:6px 0}#uxp .mut{color:#9aa3b8;font-size:11.5px}
#uxerr{border:1px solid #e0564a;background:#2a1418;border-radius:8px;padding:10px 12px;margin:10px 0}
#uxp .kpi{display:grid;grid-template-columns:repeat(auto-fit,minmax(148px,1fr));gap:8px;margin:6px 0}
#uxp .kpi div{background:#0f1626;border:1px solid #26324d;border-radius:8px;padding:8px 10px;min-width:0}
#uxp .kpi small{display:block;color:#9aa3b8;font-size:10.5px;text-transform:uppercase;letter-spacing:.5px}
#uxp .kpi b{display:block;font-size:17px;color:#fff}
#uxp .kpi i{font-style:normal;font-size:11px;color:#9aa3b8}
#uxtitle{text-align:center;font-size:16px!important;color:#e9e3d0!important}
#uxsum{display:flex;flex-wrap:wrap;gap:4px 18px;justify-content:center;font-weight:700}
#uxleg{display:flex;flex-wrap:wrap;gap:4px 14px;justify-content:center;margin:6px 0;font-size:11.5px;color:#c6ccda}
#uxleg i{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:5px}
#uxbox{position:relative}
#uxp canvas{cursor:default;display:block;width:100%;touch-action:pan-y;user-select:none;-webkit-user-select:none}
#uxp #uxu{cursor:crosshair}#uxp #uxh{cursor:pointer}
#uxbox.busy{opacity:.45}
#uxtip{position:absolute;z-index:3;pointer-events:none;background:#060b16f2;border:1px solid #e0b64a;border-radius:6px;padding:7px 9px;font-size:11.5px;width:250px}
#uxtip div{display:flex;justify-content:space-between;gap:10px}
#uxtip h4{margin:0 0 4px;font-size:12px;color:#ffe08a}
#uxp input[type=range]{width:100%;accent-color:#e0b64a}
#uxp .scroll{overflow:auto;max-height:340px}
#uxp table{width:100%;border-collapse:collapse;font-size:12px;font-variant-numeric:tabular-nums}
#uxp th,#uxp td{border-bottom:1px solid #26324d;padding:5px 6px;text-align:right;white-space:nowrap}
#uxp th{color:#9aa3b8;font-weight:700;position:sticky;top:0;background:#0f1626}
#uxp th:first-child,#uxp td:first-child{text-align:left}
#uxp tr.click{cursor:pointer}#uxp tr.click:hover{background:#182440}#uxp tr.on{background:#2c2615}
#uxp .two{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:10px}
#uxp .two>.card{margin:0}
#uxlb{display:flex;flex-wrap:wrap;gap:6px}#uxlb span{border:1px solid #26324d;padding:4px 8px;border-radius:6px}#uxlb b{display:block;color:#fff;font-size:15px}
#uxp ul{margin:0;padding-left:18px}#uxp li{margin:3px 0}
@media(max-width:600px){#uxp header h2{flex:1;font-size:14px}#uxs{order:3;flex-basis:100%}#uxp header span.lb{display:none}#uxmain{display:flex;flex-direction:column}#uxmain>section.card:first-of-type{order:-1}#uxp .kpi b{font-size:16px}#uxp th,#uxp td{padding:4px 3px;font-size:11px}#uxtip{width:215px}}
</style>
<div id="uxp" hidden role="dialog" aria-modal="true" aria-label="UTXO explorer"><div class="wrap">
<header><h2>📚 UTXO Explorer · URPD</h2><span id="uxs" role="status"></span><button id="uxr" type="button"aria-label="Actualizar">↻<span class="lb"> Actualizar</span></button><button id="uxx" type="button" aria-label="Cerrar">✕<span class="lb"> Cerrar</span></button></header>

<div class="uxbar">
 <div class="g"><b>Fecha</b><button id="uxprev" type="button" aria-label="Día anterior">◀</button><input type="date" id="uxdate" aria-label="Fecha del URPD"><button id="uxnext" type="button" aria-label="Día siguiente">▶</button><button id="uxlast" type="button">Último</button></div>
 <div class="g"><b>Eventos</b><select id="uxev" aria-label="Eventos históricos"></select></div>
 <div class="g" data-k="src"><b>Datos</b><button data-v="real">Reales</button><button data-v="sim">Ejemplo</button></div>
</div>
<div class="uxbar">
 <div class="g" data-k="mode"><b>Modo</b><button data-v="sup">Oferta (BTC)</button><button data-v="rea">Realizado (USD)</button><button data-v="unr">No realizado (USD)</button></div>
 <div class="g" data-k="coh"><b>Cohorte</b><button data-v="pl">Ganancia/Pérdida</button><button data-v="hz">Corto/Largo</button><button data-v="age">Edad</button></div>
 <div class="g" data-k="ys"><b>Eje Y</b><button data-v="lin">Lineal</button><button data-v="log">Log</button></div>
 <div class="g" data-k="xs"><b>Eje precio</b><button data-v="lin">Lineal</button><button data-v="log">Log</button></div>
 <div class="g"><b>Tramo</b><select id="uxbin" aria-label="Ancho de cada tramo de precio"><option value="0">Auto</option><option value="500">$500</option><option value="1000">$1.000</option><option value="2000">$2.000</option><option value="5000">$5.000</option><option value="10000">$10.000</option></select></div>
</div>

<div id="uxerr" hidden role="alert"></div>
<div id="uxmain">
<div class="kpi" id="uxk"></div>

<section class="card">
 <h3 id="uxtitle">Distribución de la oferta</h3>
 <div id="uxsum"></div>
 <div id="uxleg"></div>
 <div id="uxbox"><canvas id="uxu" role="img" aria-label="Distribución de BTC por precio de último movimiento"></canvas><div id="uxtip" hidden></div></div>
 <p class="mut" id="uxhint">Pasa el cursor o toca una barra. Arrastra con el ratón para ampliar un rango, doble clic para volver. En pantalla táctil, pellizca.</p>
 <div class="uxbar">
  <div class="g" id="uxlay"><b>Capas</b><button data-l="cum">% acumulado</button><button data-l="rp">Precio realizado</button><button data-l="sc">Coste corto</button><button data-l="lc">Coste largo</button></div>
  <div class="g"><b>Zoom</b><button id="uxzi" type="button" aria-label="Acercar">+</button><button id="uxzo" type="button" aria-label="Alejar">−</button><button id="uxzn" type="button">Cerca del precio</button><button id="uxza" type="button">Todo</button></div>
  <div class="g"><b>Exportar</b><button id="uxpng" type="button">PNG</button><button id="uxcsv" type="button">CSV</button></div>
 </div>
 <div class="uxbar">
  <div class="g" data-k="cmp"><b>Comparar con</b><button data-v="0">No</button><button data-v="1">1 d</button><button data-v="7">7 d</button><button data-v="30">30 d</button><button data-v="90">90 d</button><button data-v="365">1 año</button><button data-v="d">Fecha</button><input type="date" id="uxcd" aria-label="Fecha de comparación" hidden></div>
 </div>
 <div id="uxdw" hidden><p id="uxds"></p><canvas id="uxd" role="img" aria-label="Cambio por tramo de precio"></canvas></div>
</section>

<section class="card">
 <div class="uxbar" style="padding-top:0"><h3 style="margin:0">Precio de BTC · toca para viajar a esa fecha</h3>
  <div class="g" data-k="pr"><b>Rango</b><button data-v="1">1A</button><button data-v="3">3A</button><button data-v="5">5A</button><button data-v="8">8A</button><button data-v="0">Todo</button></div></div>
 <canvas id="uxh" role="img" aria-label="Histórico de precio"></canvas><p class="mut" id="uxht"></p>
</section>

<section class="card">
 <h3>¿Y si el precio fuera…?</h3>
 <label><b id="uxv"></b> <button id="uxvr" type="button">Volver al precio real</button><input id="uxg" type="range" aria-label="Precio supuesto"></label>
 <div class="scroll"><table id="uxsen"></table></div>
</section>

<div class="two">
 <section class="card"><h3>Muros y huecos cerca del precio</h3><div class="scroll"><table id="uxwall"></table></div><p class="mut">Tramos de un 4 % de ancho. Un muro es mucha oferta junta; un hueco, muy poca. Sirven para orientarse, no predicen el precio.</p></section>
 <section class="card"><h3>Corto plazo frente a largo plazo</h3><div class="scroll"><table id="uxt"></table></div><p class="mut">Corte en 150 días (la definición de BRK). La edad no dice quién es el dueño.</p></section>
</div>

<section class="card">
 <h3>Edad de los UTXO</h3>
 <canvas id="uxa" role="img" aria-label="BTC por banda de edad"></canvas>
 <p class="mut" id="uxad">Toca una barra o una fila para aislar esa banda en el URPD.</p>
 <div class="scroll"><table id="uxat"></table></div>
</section>

<section class="card"><h3>En palabras sencillas</h3><ul id="uxw"></ul></section>
</div>
<section class="card" id="uxlbw"><h3>Último bloque: entradas y salidas</h3><p id="uxlt"></p><div id="uxlb"></div></section>
<section class="card"><h3>Cómo leerlo</h3><ul>
<li><b>Oferta</b>: cada barra cuenta los BTC cuyo último movimiento fue a un precio de ese tramo. Un movimiento no implica una compra.</li>
<li><b>Realizado</b>: esos BTC valorados en dólares al precio de ese último movimiento. <b>No realizado</b>: lo que ganarían (arriba) o perderían (abajo) al precio marcado.</li>
<li>La línea discontinua blanca es el precio. A su izquierda hay ganancias; a su derecha, pérdidas.</li>
<li>El <b>precio realizado</b> es el coste medio de toda la oferta. MVRV = precio ÷ precio realizado. NUPL = ganancia neta no realizada ÷ capitalización.</li></ul></section>
</div></div>
<script>(()=>{
const $=i=>document.getElementById(i),panel=$('uxp');
const C={src:'real',mode:'sup',coh:'pl',ys:'lin',xs:'lin',cmp:'0',pr:'5',bin:0,cum:true,rp:true,sc:false,lc:false};
try{Object.assign(C,JSON.parse(localStorage.getItem('barco-utxo')||'{}'))}catch(e){}
C.src='real';
const save=()=>{try{localStorage.setItem('barco-utxo',JSON.stringify(C))}catch(e){}};
const DAY=864e5,iso=ms=>new Date(ms).toISOString().slice(0,10),ms=d=>Date.parse(d+'T00:00:00Z'),addD=(d,n)=>iso(ms(d)+n*DAY),today=()=>iso(Date.now());
const esc=s=>String(s).replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';'),clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
const nf=(v,d=0)=>v.toLocaleString(LOC(),{maximumFractionDigits:d,useGrouping:true});
const usd=v=>'$'+(Math.abs(v)>=1e4?nf(v/1e3,1)+'k':nf(v,Math.abs(v)<10?2:0));
const money=v=>{const a=Math.abs(v),s=v<0?'−':'';return s+'$'+(a>=1e12?nf(a/1e12,2)+' bill.':a>=1e9?nf(a/1e9,1)+' mil M':a>=1e6?nf(a/1e6,1)+' M':nf(a))};
const btc=v=>{const a=Math.abs(v),s=v<0?'−':'';return s+(a>=1e6?nf(a/1e6,3)+' M':nf(a))+' BTC'};
const sgn=(v,f)=>(v>0?'+':v<0?'−':'±')+f(Math.abs(v));
const pct=(a,b,d=1)=>b?nf(100*a/b,d)+' %':'—';
const fdate=d=>new Date(ms(d)).toLocaleDateString(LOC(),{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'});
const PROFIT='#00a896',LOSS='#e0564a',STH='#d95926',LTH='#3987e5',UP='#3987e5',DOWN='#d95926';
const AG=[['<1 sem',0,'#338ced'],['1 sem–1 m',7,'#e76624'],['1–3 m',30,'#00a888'],['3–6 m',90,'#d28e05'],['6–12 m',180,'#e24d8b'],['1–2 a',365,'#0aac23'],['2–5 a',730,'#9887ef'],['>5 a',1825,'#eb6263']];
const agOf=lo=>{let k=0;AG.forEach((g,i)=>{if(lo>=g[1])k=i});return k};
const EV=[['2011-06-08','Máximo 2011'],['2013-12-04','Máximo 2013'],['2015-01-14','Suelo 2015'],['2016-07-09','2º halving'],['2017-12-17','Máximo 2017'],['2018-12-15','Suelo 2018'],['2020-03-12','Desplome COVID'],['2020-05-11','3er halving'],['2021-04-13','Máximo de abril 2021'],['2021-11-10','Máximo 2021'],['2022-06-18','Capitulación Luna / 3AC'],['2022-11-21','Suelo tras FTX'],['2024-01-11','Estreno de los ETF'],['2024-04-20','4º halving'],['2024-08-05','Desarme del carry del yen'],['2025-04-08','Suelo arancelario'],['2025-10-10','Liquidaciones récord'],['2026-02-05','Capitulación de febrero']];

// ---------- bandas de edad
const RE=/(^|_)(under_1h|\d+[hdwmy]_to_\d+[hdwmy]|over_15y)(_old)?$/,UD={h:1/24,d:1,w:7,m:30,y:365},ES={h:'h',d:'d',w:' sem',m:' m',y:' a'};
function band(n){const k=n.match(RE)[2],f=x=>parseInt(x)+ES[x.slice(-1)],v=x=>parseInt(x)*UD[x.slice(-1)];
 if(k==='under_1h')return{id:n,lo:0,hi:1/24,l:'<1 h'};if(k==='over_15y')return{id:n,lo:5475,hi:6600,l:'>15 a'};
 const[a,b]=k.split('_to_');return{id:n,lo:v(a),hi:v(b),l:f(a)+'–'+f(b)}}
const SIMN='under_1h 1h_to_1d 1d_to_1w 1w_to_1m 1m_to_2m 2m_to_3m 3m_to_4m 4m_to_5m 5m_to_6m 6m_to_9m 9m_to_1y 1y_to_18m 18m_to_2y 2y_to_3y 3y_to_4y 4y_to_5y 5y_to_6y 6y_to_7y 7y_to_8y 8y_to_10y 10y_to_12y 12y_to_15y over_15y'.split(' ');
const SIMW=[.1,.9,2.5,4,3,2.5,2.2,2,2,5,5.5,8,7,11,8,7,5,4,3.5,6,4,4,2.8];

// ---------- parte = una cohorte: coste medio x, BTC s, valor realizado rc por tramo
function mkPart(rows){rows.sort((a,b)=>a[0]-b[0]);const n=rows.length,p={x:new Float64Array(n),s:new Float64Array(n),rc:new Float64Array(n),S:0,R:0};
 rows.forEach(([x,s,rc],i)=>{p.x[i]=x;p.s[i]=s;p.rc[i]=rc;p.S+=s;p.R+=rc});return p}
const merge=l=>mkPart(l.flatMap(p=>Array.from(p.x,(x,i)=>[x,p.s[i],p.rc[i]])));
const sumP=(p,P)=>{let sp=0,rp=0;for(let i=0;i<p.x.length&&p.x[i]<=P;i++){sp+=p.s[i];rp+=p.rc[i]}return{sp,rp}};
const statP=(p,P)=>{const{sp}=sumP(p,P);return{s:p.S,cost:p.S?p.R/p.S:0,prof:sp,pnl:p.S*P-p.R,mvrv:p.R?P*p.S/p.R:0}};

// ---------- datos reales (BRK)
const root=()=>conf.src==='brk'?conf.url:'https://bitview.space';
const cache=new Map();
function getJ(path,ttl){const url=root()+'/api'+path,h=cache.get(url);if(h&&(!ttl||Date.now()-h.t<ttl))return h.p;
 const p=fetch(url,{signal:AbortSignal.timeout(30000)}).then(r=>{if(!r.ok)throw Error('HTTP '+r.status);return r.json()});
 cache.set(url,{t:Date.now(),p});p.catch(()=>cache.delete(url));if(cache.size>400)cache.delete(cache.keys().next().value);return p}
const HALF={lin200:100,lin500:250,lin1000:500};
function parse(j,agg){const b=j.buckets||[],col=!Array.isArray(b),price=col?b.price||[]:b.map(q=>q.price??q.price_floor),sup=col?b.supply||[]:b.map(q=>q.supply),rc=col?b.realized_cap||[]:b.map(q=>q.realized_cap);
 const k=sup.reduce((a,v)=>a+v,0)>1e9?1e-8:1;
 return mkPart(price.map((p,i)=>{const s=sup[i]*k,r=rc[i]??s*(p+(HALF[agg]||0));return[s>0?r/s:p,s,r]}))}
const q=(id,d,agg)=>getJ('/urpd/'+id+(d?'/'+d:'')+'?agg='+agg,d&&d<addD(today(),-1)?0:6e4);
let COH=null,COHr='';
async function cohorts(){if(COH&&COHr===root())return COH;
 const l=(await getJ('/urpd',3e5)).map(c=>c.id||c.name||c),ages=l.filter(n=>RE.test(n)&&!/^addr/.test(n)).map(band).sort((a,b)=>a.lo-b.lo);
 if(!ages.length&&!l.includes('all'))throw Error('la fuente no publica cohortes URPD');
 COHr=root();return COH={l,ages}}
const aggBy=p=>C.xs==='log'?'log200':p==null?'lin500':p<3000?'raw':p<15000?'lin200':'lin500';
const aggFor=d=>aggBy(d?priceAt(d):H?H.p[H.p.length-1]:null);
async function realSnap(d,agg){const c=await cohorts();
 if(c.l.includes('all')&&c.l.includes('sth')&&c.l.includes('lth')){
  const a=await q('all',d,agg),[s,l]=await Promise.all([q('sth',d,agg),q('lth',d,agg)]);
  return{date:String(a.date),close:a.close,height:a.height,agg,api:a,all:parse(a,agg),sth:parse(s,agg),lth:parse(l,agg),ages:null}}
 const{ages,head}=await realAges(d,agg),m=f=>merge(ages.filter(f).map(b=>b.part));
 return{date:String(head.date),close:head.close,height:head.height,agg,all:m(()=>true),sth:m(b=>b.lo<150),lth:m(b=>b.lo>=150),ages}}
async function realAges(d,agg,stale){const c=await cohorts(),out=[];let head=null;
 for(let i=0;i<c.ages.length&&!stale?.();i+=5)out.push(...await Promise.all(c.ages.slice(i,i+5).map(async b=>{const j=await q(b.id,d,agg);head=head||j;return{...b,part:parse(j,agg)}})));
 return{ages:out,head}}

// ---------- ejemplo simulado (cifras inventadas)
const AN=[['2009-01-03',.02],['2010-07-18',.07],['2011-06-08',29],['2011-11-18',2.2],['2013-04-09',220],['2013-07-05',70],['2013-12-04',1130],['2015-01-14',175],['2016-07-09',650],['2017-12-17',19000],['2018-12-15',3200],['2019-06-26',12800],['2020-03-12',4900],['2020-05-11',8700],['2021-04-13',63500],['2021-07-20',29800],['2021-11-10',65000],['2022-06-18',19000],['2022-11-21',15800],['2023-04-12',30200],['2023-10-01',27000],['2024-03-13',73000],['2024-08-05',54000],['2025-01-20',102000],['2025-04-08',76000],['2025-10-06',124700],['2026-02-05',63000],['2026-05-05',80000],['2026-07-01',58500],['2026-09-18',77400],['2026-12-23',47000]].map(([d,p])=>[ms(d),Math.log(p)]);
function simPrice(t){let i=1;while(i<AN.length-1&&AN[i][0]<t)i++;const[a,u]=AN[i-1],[b,v]=AN[i],k=clamp((t-a)/(b-a),0,1),d=t/DAY,env=Math.sin(Math.PI*k);
 return Math.exp(u+(v-u)*k+env*(.09*Math.sin(d/11)+.06*Math.sin(d/4.3)+.04*Math.sin(d*1.7)))}
const SUP=[['2009-01-03',0],['2012-11-28',105e5],['2016-07-09',1575e4],['2020-05-11',18375e3],['2024-04-20',19688e3],['2028-04-01',20344e3]].map(([d,v])=>[ms(d),v]);
const simSupply=t=>{let i=1;while(i<SUP.length-1&&SUP[i][0]<t)i++;const[a,u]=SUP[i-1],[b,v]=SUP[i];return u+(v-u)*clamp((t-a)/(b-a),0,1)};
function simSnap(d){const t=ms(d),max=(t-ms('2009-01-03'))/DAY,bs=SIMN.map(band).filter(b=>b.lo<max),W=bs.reduce((a,_,i)=>a+SIMW[i],0),S=simSupply(t);
 const ages=bs.map((b,i)=>{const s=S*SIMW[i]/W,hi=Math.min(b.hi,max),N=hi-b.lo<8?60:420,rows=[];
  for(let j=0;j<N;j++){const a=b.lo+(hi-b.lo)*(j+.5)/N,r=Math.sin(j*12.9898+i*78.233)*43758.5453,x=simPrice(t-a*DAY)*(1+.14*(r-Math.floor(r)-.5));rows.push([x,s/N,x*s/N])}
  return{...b,part:mkPart(rows)}});
 const m=f=>merge(ages.filter(f).map(b=>b.part));
 return{date:d,close:simPrice(t),agg:'raw',sim:true,all:m(()=>true),sth:m(b=>b.lo<150),lth:m(b=>b.lo>=150),ages}}

// ---------- histórico de precio
let H=null,Hk='';
async function loadHist(){const key=C.src==='sim'?'sim':root();if(H&&Hk===key)return;
 const start='2010-08-01',t0=ms(start);
 if(C.src==='sim'){const t=[],p=[];for(let x=t0;x<=ms(today());x+=DAY){t.push(x);p.push(simPrice(x))}H={t,p};Hk=key;return}
 try{const j=await getJ('/series/price_close/day1?start='+start+'&limit=10000',3e5),a=Array.isArray(j)?j:j.data,t=[],p=[];
  if(!a||Math.abs(t0+(a.length-1)*DAY-Date.now())>12*DAY)throw Error('serie de precio inesperada');
  a.forEach((v,i)=>{if(v>0){t.push(t0+i*DAY);p.push(v)}});H={t,p};Hk=key}catch(e){H=null;Hk=''}}
function priceAt(d){if(!H)return null;const t=ms(d);let a=0,b=H.t.length-1;while(a<b){const m=(a+b+1)>>1;H.t[m]<=t?a=m:b=m-1}return H.p[a]}

// ---------- estado
let date=null,cur=null,old=null,P=null,view=null,sel=null,gen=0,cgen=0,M=null,hov=null,drag=null,Hg=null;
const price=()=>P??cur.close;
const firstDate='2010-08-01';
function events(){const s=$('uxev');let h='<option value="">Elegir…</option><option value="last">Último'+(H?' ('+usd(H.p[H.p.length-1])+')':'')+'</option>';const l=EV.map(e=>[...e]);
 if(H){let im=0;H.p.forEach((v,i)=>{if(v>H.p[im])im=i});let il=im;for(let i=im;i<H.p.length;i++)if(H.p[i]<H.p[il])il=i;
  l.push([iso(H.t[im]),'Máximo histórico']);if(il>im+20)l.push([iso(H.t[il]),'Mínimo desde el máximo'])}
 l.sort((a,b)=>b[0].localeCompare(a[0]));h+=l.map(([d,n])=>'<option value="'+d+'">'+fdate(d)+' · '+n+(H?' ('+usd(priceAt(d))+')':'')+'</option>').join('');s.innerHTML=h;s.value=date||'last';if(s.selectedIndex<0)s.value=''}

// ---------- modelo del gráfico principal
const L=64,R=40,T=20,B=26;
function selPart(S){if(sel===null)return null;const b=S.ages?.find(a=>a.id===sel);return b?b.part:null}
function autoRange(){const p=cur.all,Pn=price();let c=0,top=Pn;for(let i=0;i<p.x.length;i++){c+=p.s[i];top=p.x[i];if(c>=p.S*.998)break}
 const hi=Math.max(top,Pn*1.15,C.sc?cur.sth.R/(cur.sth.S||1)*1.05:0)*1.02;return[C.xs==='log'?.1:0,hi]}
const nice=v=>{const m=10**Math.floor(Math.log10(v));return[1,2,2.5,5,10].map(k=>k*m).find(x=>x>=v*.999)};
function edges(a,b,pw){const max=Math.max(30,pw/3.5);
 if(C.xs==='log'){const dec=Math.log10(b/a),per=[200,100,50,40,20,10,5].find(n=>n*dec<=max)||5,k0=Math.floor(Math.log10(a)*per),k1=Math.max(k0+1,Math.ceil(Math.log10(b)*per)),E=[];
  for(let k=k0;k<=k1;k++)E.push(10**(k/per));return{E,at:x=>x>0?Math.floor(Math.log10(x)*per+1e-9)-k0:-1,w:null}}
 const w0={lin200:200,lin500:500,lin1000:1000}[cur.agg]||1;let w=+C.bin;
 if(w)w=Math.max(w,w0);else{let v=Math.max((b-a)/max,w0);for(let i=0;i<40;i++){w=nice(v);if(Math.abs(w/w0-Math.round(w/w0))<1e-9)break;v=w*1.01}}
 const lo=Math.floor(a/w)*w,N=clamp(Math.ceil((b-lo)/w),1,3000),E=[];for(let i=0;i<=N;i++)E.push(lo+i*w);return{E,at:x=>Math.floor((x-lo)/w),w}}
const val=(p,i,P_)=>C.mode==='sup'?p.s[i]:C.mode==='rea'?p.rc[i]:p.s[i]*P_-p.rc[i];
function binPart(p,ed,N,P_,put,under){for(let i=0;i<p.x.length;i++){let n=ed.at(p.x[i]);if(n<0){if(under)n=0;else continue}if(n>=N)continue;put(n,val(p,i,P_),i)}}
function model(){const W=$('uxu').clientWidth,pw=W-L-R,P_=price(),[a,b]=view||autoRange(),ed=edges(a,b,pw),E=ed.E,N=E.length-1,under=!view&&C.xs==='log';
 let keys,cols,st;const z=n=>Array.from({length:n},()=>new Float64Array(N));
 const one=selPart(cur),ageOK=cur.ages;
 if(one){keys=['Resto',cur.ages.find(a=>a.id===sel).l];cols=['#3b465f','#ffd23f'];st=z(2);binPart(cur.all,ed,N,P_,(n,v)=>st[0][n]+=v,under);binPart(one,ed,N,P_,(n,v)=>{st[1][n]+=v;st[0][n]-=v},under)}
 else if(C.coh==='hz'){keys=['Corto plazo (<150 d)','Largo plazo (≥150 d)'];cols=[STH,LTH];st=z(2);binPart(cur.sth,ed,N,P_,(n,v)=>st[0][n]+=v,under);binPart(cur.lth,ed,N,P_,(n,v)=>st[1][n]+=v,under)}
 else if(C.coh==='age'&&ageOK){keys=AG.map(g=>g[0]);cols=AG.map(g=>g[2]);st=z(8);cur.ages.forEach(bd=>{const k=agOf(bd.lo);binPart(bd.part,ed,N,P_,(n,v)=>st[k][n]+=v,under)})}
 else{keys=['En ganancias','En pérdidas'];cols=[PROFIT,LOSS];st=z(2);binPart(cur.all,ed,N,P_,(n,v,i)=>st[cur.all.x[i]<=P_?0:1][n]+=v,under)}
 const sup=new Float64Array(N),rc=new Float64Array(N),tot=new Float64Array(N);
 binPart(cur.all,ed,N,P_,(n,v,i)=>{sup[n]+=cur.all.s[i];rc[n]+=cur.all.rc[i]},under);
 const main=one||cur.all;binPart(main,ed,N,P_,(n,v)=>tot[n]+=v,under);
 let total=0,below=0;for(let i=0;i<main.x.length;i++){const v=val(main,i,P_);total+=v;if(!under&&ed.at(main.x[i])<0)below+=v}
 const cum=new Float64Array(N);let c=below;for(let n=0;n<N;n++){c+=tot[n];cum[n]=total?c/total:0}
 let prev=null;if(old&&C.cmp!=='0'){const op=selPart(old)||(sel===null?old.all:null);if(op){prev=new Float64Array(N);binPart(op,ed,N,C.mode==='unr'?old.close:P_,(n,v)=>prev[n]+=v,under)}}
 M={W,pw,E,N,ed,keys,cols,st,sup,rc,tot,cum,total,prev,under,a:E[0],b:E[N]}}
const xOf=v=>L+M.pw*(C.xs==='log'?Math.log(Math.max(v,M.a)/M.a)/Math.log(M.b/M.a):(v-M.a)/(M.b-M.a));
const vOf=px=>{const f=clamp((px-L)/M.pw,0,1);return C.xs==='log'?M.a*(M.b/M.a)**f:M.a+f*(M.b-M.a)};

function fit(c,h){const w=c.clientWidth,d=devicePixelRatio||1,g=c.getContext('2d');if(c.width!==Math.round(w*d)||c.height!==Math.round(h*d)){c.width=Math.round(w*d);c.height=Math.round(h*d);c.style.height=h+'px'}
 g.setTransform(d,0,0,d,0,0);g.clearRect(0,0,w,h);g.font='10.5px "Courier New",monospace';return[g,w]}
const rect=(g,x,y,w,h,c)=>{g.fillStyle=c;g.fillRect(x,y,w,h)},text=(g,s,x,y,c='#9aa3b8',a='center')=>{g.fillStyle=c;g.textAlign=a;g.fillText(s,x,y)};
const short=v=>{const a=Math.abs(v),s=v<0?'−':'',p=C.mode==='sup'?'':'$';return s+p+(a>=1e9?nf(a/1e9,1)+' mil M':a>=1e6?nf(a/1e6,1)+'M':a>=1e3?nf(a/1e3,1)+'k':nf(a))};
function vline(g,x,c,y0,y1,dash=[5,4]){g.save();g.strokeStyle=c;g.lineWidth=1.3;g.setLineDash(dash);g.beginPath();g.moveTo(x,y0);g.lineTo(x,y1);g.stroke();g.restore()}
function ticksX(){const o=[];if(C.xs==='log'){const many=Math.log10(M.b/M.a)>3;for(let e=Math.floor(Math.log10(M.a));e<=Math.log10(M.b);e++)for(const k of many?[1]:[1,2,5]){const v=k*10**e;if(v>=M.a&&v<=M.b)o.push(v)}}
 else{const s=nice((M.b-M.a)/Math.max(3,M.pw/85));for(let v=Math.ceil(M.a/s)*s;v<=M.b;v+=s)o.push(v)}return o}
function chart(){if(!cur)return;const h=Math.round(clamp(innerHeight*.56,320,560));const[g,W]=fit($('uxu'),h);if(W<60)return;
 const{N,E,st,tot,prev,cols}=M,pos=new Float64Array(N),neg=new Float64Array(N);
 st.forEach(a=>a.forEach((v,n)=>v>=0?pos[n]+=v:neg[n]+=v));
 let mx=0,mn=0;for(let n=0;n<N;n++){mx=Math.max(mx,pos[n],prev?prev[n]:0);mn=Math.min(mn,neg[n],prev?prev[n]:0)}
 if(!mx&&!mn)mx=1;
 // el primer tramo (monedas de precio casi cero) se recorta si aplastaría al resto
 let clip=0;if(C.ys==='lin'&&M.E[0]<=price()*.02&&N>8){let m2=0;for(let n=1;n<N;n++)m2=Math.max(m2,pos[n],prev?prev[n]:0);if(m2&&pos[0]>m2*1.5){clip=pos[0];mx=m2*1.18}}
 const ph=h-T-B,log=C.ys==='log',floor=Math.max(mx,-mn)/1e4,f=v=>log?Math.max(0,Math.log10(Math.abs(v)/floor)):Math.abs(v),up=f(mx),dn=mn<0?f(mn):0,zero=T+ph*up/((up+dn)||1),k=ph/((up+dn)||1),Y=v=>v>=0?zero-f(v)*k:zero+f(v)*k;
 // rejilla
 const marks=[];if(log){for(let e=Math.ceil(Math.log10(floor));10**e<=Math.max(mx,-mn);e++){if(10**e<=mx)marks.push(10**e);if(-(10**e)>=mn&&mn<0)marks.push(-(10**e))}}
 else{const s=nice((mx-mn)/5);for(let v=Math.ceil(mn/s)*s;v<=mx*1.001;v+=s)marks.push(v)}
 for(const v of marks){rect(g,L,Math.round(Y(v)),M.pw,1,'#1f2a44');text(g,short(v),L-6,Y(v)+3.5,'#9aa3b8','right')}
 rect(g,L,Math.round(zero),M.pw,1,'#47557a');
 if(cur.sim){g.save();g.font='700 '+clamp(W/16,18,54)+'px "Courier New",monospace';text(g,'EJEMPLO SIMULADO',L+M.pw/2,T+ph*.36,'rgba(255,190,90,.17)');g.restore()}
 // barras
 g.save();g.beginPath();g.rect(L,T,M.pw,ph);g.clip();
 for(let n=0;n<N;n++){const x0=xOf(E[n]),x1=xOf(E[n+1]),dx=x1-x0,w=Math.max(.8,dx-(dx>=4?1:0));
  if(n===hov)rect(g,x0,T,dx,ph,'rgba(255,255,255,.08)');
  for(const dir of[1,-1]){const sum=dir>0?pos[n]:neg[n];if(!sum)continue;const H_=f(sum)*k;let acc=0;
   for(let s=0;s<st.length;s++){const v=st[s][n];if(!v||(v>0)!==(dir>0))continue;const a0=acc/sum*H_,a1=(acc+v)/sum*H_;acc+=v;rect(g,x0,dir>0?zero-a1:zero+a0,w,Math.max(.6,a1-a0),cols[s])}}}
 if(prev){g.strokeStyle='#ffffff';g.lineWidth=1;g.globalAlpha=.85;g.beginPath();for(let n=0;n<N;n++){const y=prev[n]?Y(prev[n]):zero;n?g.lineTo(xOf(E[n]),y):g.moveTo(xOf(E[n]),y);g.lineTo(xOf(E[n+1]),y)}g.stroke();g.globalAlpha=1}
 g.restore();
 if(clip)text(g,'▲ '+short(clip),xOf(E[0])+4,T-7,cols[0],'left');
 if(C.cum&&C.mode!=='unr'){const Yc=v=>T+ph*(1-v);g.strokeStyle='#f7931a';g.lineWidth=2;g.lineJoin='round';g.beginPath();for(let n=0;n<N;n++){const x=xOf(E[n+1]);n?g.lineTo(x,Yc(M.cum[n])):g.moveTo(x,Yc(M.cum[n]))}g.stroke();
  for(let i=0;i<=10;i+=2)text(g,i*10+'%',W-R+5,Yc(i/10)+3.5,'#d9a15a','left')}
 for(const v of ticksX()){const x=xOf(v);rect(g,x,h-B,1,4,'#47557a');text(g,usd(v),clamp(x,L+14,W-R-14),h-8)}
 // líneas de precio y coste
 const lines=[[price(),'#ffffff',(P!==null?'Supuesto ':'Precio ')+usd(price())]];
 if(C.rp)lines.push([cur.all.R/cur.all.S,'#7fe9ff','Realizado '+usd(cur.all.R/cur.all.S)]);
 if(C.sc&&cur.sth.S)lines.push([cur.sth.R/cur.sth.S,'#ff9a5c','Coste corto '+usd(cur.sth.R/cur.sth.S)]);
 if(C.lc&&cur.lth.S)lines.push([cur.lth.R/cur.lth.S,'#8fbfff','Coste largo '+usd(cur.lth.R/cur.lth.S)]);
 lines.forEach(([v,c,l],i)=>{if(v<M.a||v>M.b)return;const x=xOf(v),right=x>W*.62,y=T+10+i*14;vline(g,x,c,T,h-B,i?[2,4]:[6,4]);const tw=g.measureText(l).width;rect(g,right?x-tw-8:x+3,y-10,tw+5,13,'rgba(6,11,22,.85)');text(g,l,right?x-5:x+5,y,c,right?'right':'left')});
 if(drag&&drag.sel&&Math.abs(drag.x1-drag.x0)>4){rect(g,Math.min(drag.x0,drag.x1),T,Math.abs(drag.x1-drag.x0),ph,'rgba(224,182,74,.18)')}}

function delta(){const w=$('uxdw');w.hidden=C.cmp==='0';if(w.hidden||!cur)return;
 if(!old){$('uxds').textContent=oldMsg;const c=$('uxd');c.style.height='0px';c.height=0;return}
 if(!M.prev){$('uxds').textContent=oldMsg||'Cargando esa banda para comparar…';return}
 const[g,W]=fit($('uxd'),170);const{N,E,tot,prev}=M,d=Array.from({length:N},(_,n)=>tot[n]-prev[n]),mx=Math.max(1,...d.map(Math.abs));let inn=0,out=0,iu=0,id=0;
 d.forEach((v,n)=>{v>0?inn+=v:out-=v;if(v>d[iu])iu=n;if(v<d[id])id=n});
 rect(g,L,85,M.pw,1,'#47557a');for(const v of[mx,-mx]){const y=85-v/mx*70;rect(g,L,y,M.pw,1,'#1f2a44');text(g,(v>0?'+':'−')+short(Math.abs(v)),L-6,y+3.5,'#9aa3b8','right')}
 for(let n=0;n<N;n++){const x0=xOf(E[n]),dx=xOf(E[n+1])-x0,h=Math.abs(d[n])/mx*70;if(h<.3)continue;rect(g,x0,d[n]>0?85-h:86,Math.max(.8,dx-(dx>=4?1:0)),h,d[n]>0?UP:DOWN)}
 if(hov!==null&&hov<N)rect(g,xOf(E[hov]),10,xOf(E[hov+1])-xOf(E[hov]),150,'rgba(255,255,255,.08)');
 const f=C.mode==='sup'?btc:money,rg=n=>usd(E[n])+'–'+usd(E[n+1]);
 $('uxds').innerHTML='Cambio desde el <b>'+esc(fdate(old.date))+'</b> (precio entonces '+usd(old.close)+', hoy '+usd(cur.close)+'). <span style="color:'+UP+'">■ subió '+f(inn)+'</span> · <span style="color:'+DOWN+'">■ bajó '+f(out)+'</span>.'+(d[iu]>0?' Mayor subida en '+rg(iu)+' ('+sgn(d[iu],f)+').':'')+(d[id]<0?' Mayor bajada en '+rg(id)+' ('+sgn(d[id],f)+').':'')+' La línea blanca del gráfico es la fecha antigua.'}

// ---------- textos, tarjetas y tablas
function headline(){const Pn=price(),a=statP(cur.all,Pn),api=cur.api?.in_profit?.supply,exact=P===null&&api!=null;return{...a,prof:exact?api:a.prof}}
function kpis(){const Pn=price(),a=headline(),s=statP(cur.sth,Pn),l=statP(cur.lth,Pn),o=old&&C.cmp!=='0'?{P:old.close,a:statP(old.all,old.close),s:statP(old.sth,old.close),l:statP(old.lth,old.close)}:null;
 const d=(v,w,f)=>o?' · '+sgn(v-w,f):'',rel=(v,w)=>o&&w?' · '+sgn(100*(v/w-1),x=>nf(x,1)+' %'):'',pts=x=>nf(x,1)+' pts',two=x=>nf(x,2),three=x=>nf(x,3);
 const nupl=1-a.cost/Pn,onupl=o?1-o.a.cost/o.P:0;
 $('uxk').innerHTML=[[P!==null?'Precio supuesto':'Precio BTC',usd(Pn),(P!==null?'real '+usd(cur.close):fdate(cur.date))+rel(Pn,o?.P)],
  ['Precio realizado',usd(a.cost),'coste medio'+rel(a.cost,o?.a.cost)],['MVRV',nf(a.mvrv,2),'precio ÷ realizado'+d(a.mvrv,o?.a.mvrv,two)],
  ['En ganancias',pct(a.prof,a.s),btc(a.prof)+(o?' · '+sgn(100*(a.prof/a.s-o.a.prof/o.a.s),pts):'')],['NUPL',nf(nupl,3),money(a.pnl)+' netos'+d(nupl,onupl,three)],
  ['Coste corto plazo',s.s?usd(s.cost):'—','MVRV '+nf(s.mvrv,2)+rel(s.cost,o?.s.cost)],['Coste largo plazo',l.s?usd(l.cost):'—','MVRV '+nf(l.mvrv,2)+rel(l.cost,o?.l.cost)],
  ['Cap. realizada',money(cur.all.R),'mercado '+money(cur.all.S*Pn)]].map(([t,v,x])=>'<div><small>'+t+'</small><b>'+v+'</b><i>'+x+'</i></div>').join('')}
function heads(){const Pn=price(),a=headline(),los=a.s-a.prof;
 $('uxtitle').textContent=(C.mode==='sup'?'Distribución de la oferta':C.mode==='rea'?'Valor realizado por precio':'Ganancia y pérdida no realizadas')+' a '+fdate(cur.date)+' [URPD]';
 $('uxsum').innerHTML='<span style="color:#f7931a">Oferta total '+btc(a.s)+'</span><span style="color:'+PROFIT+'">En ganancias '+btc(a.prof)+' ('+pct(a.prof,a.s)+')</span><span style="color:'+LOSS+'">En pérdidas '+btc(los)+' ('+pct(los,a.s)+')</span>';
 let h=M.keys.map((k,i)=>'<span><i style="background:'+M.cols[i]+'"></i>'+k+'</span>').join('');
 if(C.cum&&C.mode!=='unr')h+='<span><i style="background:#f7931a;height:3px;vertical-align:middle"></i>% acumulado (eje derecho)</span>';
 if(sel!==null)h+='<button type="button" id="uxunsel">✕ Quitar filtro de edad</button>';
 if(C.coh==='age'&&!cur.ages&&sel===null)h+='<span class="mut">Cargando bandas de edad…</span>';
 $('uxleg').innerHTML=h}
function sens(){const c=cur.close,base=sumP(cur.all,c).sp;
 $('uxsen').innerHTML='<tr><th>Movimiento</th><th>Precio</th><th>En ganancias</th><th>BTC que cambian</th><th>No realizado neto</th><th>MVRV</th></tr>'+[-50,-30,-20,-10,-5,0,5,10,20,30,50].map(m=>{const p=c*(1+m/100),a=statP(cur.all,p),ch=a.prof-base;
  return'<tr class="click'+((m===0&&P===null)||(P!==null&&Math.abs(P-p)<1)?' on':'')+'" data-p="'+(m?p:'')+'"><td>'+(m?sgn(m,x=>x+' %'):'Ahora')+'</td><td>'+usd(p)+'</td><td>'+pct(a.prof,a.s)+'</td><td style="color:'+(ch>0?PROFIT:ch<0?LOSS:'inherit')+'">'+(m?(ch>0?'ganan ':'pierden ')+btc(Math.abs(ch)):'—')+'</td><td>'+money(a.pnl)+'</td><td>'+nf(a.mvrv,2)+'</td></tr>'}).join('');
 $('uxv').textContent=usd(price())+(P!==null?' ('+sgn(100*(P/c-1),x=>nf(x,1)+' %')+')':'');$('uxvr').disabled=P===null}
function windows(p,lo,hi){const out=[];let j=0,s=0,i0=0;while(i0<p.x.length&&p.x[i0]<lo)i0++;j=i0;
 for(let i=i0;i<p.x.length&&p.x[i]<hi;i++){const end=p.x[i]*1.04;while(j<p.x.length&&p.x[j]<end&&p.x[j]<hi)s+=p.s[j++];out.push({a:p.x[i],b:Math.min(end,hi),s});s-=p.s[i]}return out}
const inR=(p,a,b)=>{let s=0;for(let i=0;i<p.x.length;i++)if(p.x[i]>=a&&p.x[i]<b)s+=p.s[i];return s};
function walls(){const Pn=price(),p=cur.all;
 const top=(lo,hi,n)=>{const out=[];for(const w of windows(p,lo,hi).sort((a,b)=>b.s-a.s)){if(out.length>=n)break;if(out.every(o=>w.b<=o.a||w.a>=o.b))out.push(w)}return out};
 const gaps=[];for(let a=Pn*.76;a<Pn*1.23;a*=1.04)gaps.push({a,b:a*1.04,s:inR(p,a,a*1.04)});gaps.sort((a,b)=>a.s-b.s);
 const row=(t,w,c)=>'<tr class="click" data-a="'+w.a+'" data-b="'+w.b+'"><td><span style="color:'+c+'">■</span> '+t+'</td><td>'+usd(w.a)+'–'+usd(w.b)+'</td><td>'+sgn(100*((w.a+w.b)/2/Pn-1),x=>nf(x,1)+' %')+'</td><td>'+btc(w.s)+'</td><td>'+pct(w.s,p.S)+'</td><td>'+pct(Math.min(inR(cur.sth,w.a,w.b),w.s),w.s,0)+'</td></tr>';
 $('uxwall').innerHTML='<tr><th>Tipo</th><th>Tramo</th><th>Del precio</th><th>BTC</th><th>Del total</th><th>Corto pl.</th></tr>'+top(Pn,Pn*2.6,3).sort((a,b)=>b.a-a.a).map(w=>row('Muro arriba',w,LOSS)).join('')+top(Pn*.4,Pn,3).sort((a,b)=>b.a-a.a).map(w=>row('Muro abajo',w,PROFIT)).join('')+gaps.slice(0,2).map(w=>row('Hueco',w,'#9aa3b8')).join('')}
function cohortTable(){const Pn=price(),S=cur.all.S;
 $('uxt').innerHTML='<tr><th>Grupo</th><th>BTC</th><th>Del total</th><th>Coste</th><th>MVRV</th><th>En ganancias</th><th>No realizado</th></tr>'+[['Corto (&lt;150 d)',cur.sth],['Largo (≥150 d)',cur.lth],['Todos',cur.all]].map(([n,p])=>{const o=statP(p,Pn);return'<tr><td>'+n+'</td><td>'+btc(o.s)+'</td><td>'+pct(o.s,S)+'</td><td>'+usd(o.cost)+'</td><td>'+nf(o.mvrv,2)+'</td><td>'+pct(o.prof,o.s)+'</td><td>'+money(o.pnl)+'</td></tr>'}).join('')}
function ages(){const t=$('uxat'),c=$('uxa');if(!cur.ages){t.innerHTML='<tr><td>Cargando bandas de edad…</td></tr>';c.height=0;c.style.height='0px';return}
 const Pn=price(),A=cur.ages,[g,W]=fit(c,210),n=A.length,dx=(W-48)/n,mx=Math.max(...A.map(a=>a.part.S))||1;
 for(let i=0;i<=4;i++){const y=140-130*i/4;rect(g,44,y,W-48,1,'#1f2a44');const v=mx*i/4;text(g,!v?'0':v>=1e6?nf(v/1e6,1)+'M':nf(v/1e3)+'k',40,y+3.5,'#9aa3b8','right')}
 A.forEach((a,i)=>{const x=44+i*dx,h=a.part.S/mx*130;g.globalAlpha=sel===null||sel===a.id?1:.3;rect(g,x+1,140-h,Math.max(1,dx-2),h,AG[agOf(a.lo)][2]);
  g.save();g.translate(x+dx/2+3,146);g.rotate(-Math.PI/2);text(g,a.l,0,0,'#c6ccda','right');g.restore();g.globalAlpha=1});
 t.innerHTML='<tr><th>Edad</th><th>BTC</th><th>Del total</th><th>Coste medio</th><th>MVRV</th><th>En ganancias</th></tr>'+A.map(a=>{const o=statP(a.part,Pn);return'<tr class="click'+(sel===a.id?' on':'')+'" data-id="'+esc(a.id)+'"><td><span style="color:'+AG[agOf(a.lo)][2]+'">■</span> '+a.l+'</td><td>'+btc(o.s)+'</td><td>'+pct(o.s,cur.all.S)+'</td><td>'+(o.s?usd(o.cost):'—')+'</td><td>'+(o.s?nf(o.mvrv,2):'—')+'</td><td>'+pct(o.prof,o.s)+'</td></tr>'}).join('');
 const s=A.find(a=>a.id===sel);$('uxad').textContent=s?'Aislada la banda '+s.l+' en el URPD. Tócala otra vez para quitar el filtro.':'Toca una barra o una fila para aislar esa banda en el URPD.'}
function words(){const Pn=price(),a=headline(),s=statP(cur.sth,Pn),l=statP(cur.lth,Pn),m=a.mvrv;
 const Lw=['De cada 100 BTC, unos <b>'+nf(100*a.prof/a.s)+'</b> se movieron por última vez a un precio igual o menor que '+usd(Pn)+' (están en ganancias).',
  'El coste medio de toda la oferta es <b>'+usd(a.cost)+'</b>: el mercado vale '+nf(m,2)+' veces lo que “costó”. '+(m<1?'De media se está en pérdidas.':m<2?'Ganancia media moderada.':'Ganancia media alta.')];
 if(s.s)Lw.push('Lo movido en los últimos 150 días tiene un coste medio de <b>'+usd(s.cost)+'</b>: de media '+(Pn>=s.cost?'gana':'pierde')+' un '+nf(Math.abs(Pn/s.cost-1)*100,1)+' %.');
 if(l.s)Lw.push('Lo parado más de 150 días tiene un coste medio de <b>'+usd(l.cost)+'</b> y el '+pct(l.prof,l.s,0)+' está en ganancias.');
 const near=inR(cur.all,Pn*.9,Pn*1.1);Lw.push('A ±10 % del precio se concentran <b>'+btc(near)+'</b> ('+pct(near,a.s)+' de la oferta): es lo que cambiaría de estado con un movimiento corto.');
 $('uxw').innerHTML=Lw.map(x=>'<li>'+x+'</li>').join('')}
function history(){const c=$('uxh');if(!H){c.height=0;c.style.height='0px';$('uxht').textContent='Sin histórico de precio de esta fuente.';return}
 const[g,W]=fit(c,140),end=H.t[H.t.length-1],yr=+C.pr,t0=yr?Math.max(H.t[0],end-yr*365.25*DAY):H.t[0];let i0=0;while(H.t[i0]<t0)i0++;
 let mn=1e12,mx=0;for(let i=i0;i<H.p.length;i++){mn=Math.min(mn,H.p[i]);mx=Math.max(mx,H.p[i])}
 const log=mx/mn>8,f=v=>log?Math.log(v):v,X=t=>L+(W-L-8)*(t-H.t[i0])/(end-H.t[i0]||1),Y=v=>112-104*(f(v)-f(mn))/(f(mx)-f(mn)||1);
 Hg={t0:H.t[i0],end,x0:L,w:W-L-8};
 for(const v of[mn,log?Math.sqrt(mn*mx):(mn+mx)/2,mx]){rect(g,L,Y(v),W-L-8,1,'#1f2a44');text(g,usd(v),L-6,Y(v)+3.5,'#9aa3b8','right')}
 const y0=new Date(H.t[i0]).getUTCFullYear(),y1=new Date(end).getUTCFullYear(),step=Math.ceil((y1-y0+1)/Math.max(2,(W-L)/55));
 if(y1-y0<2)for(let k=0;k<12;k+=2){const t=Date.UTC(y1-1,k,1),u=Date.UTC(y1,k,1);for(const v of[t,u])if(v>H.t[i0]+10*DAY&&v<end)text(g,new Date(v).toLocaleDateString(LOC(),{month:'short',timeZone:'UTC'}),X(v),134)}
 else for(let y=y0+1;y<=y1;y+=step)text(g,String(y),X(Date.UTC(y,0,1)),134);
 g.strokeStyle='#aab4cc';g.lineWidth=1.3;g.beginPath();const sk=Math.max(1,Math.floor((H.p.length-i0)/(W*2)));for(let i=i0;i<H.p.length;i+=sk){i>i0?g.lineTo(X(H.t[i]),Y(H.p[i])):g.moveTo(X(H.t[i]),Y(H.p[i]))}g.lineTo(X(end),Y(H.p[H.p.length-1]));g.stroke();
 for(const[d]of EV){const t=ms(d);if(t<H.t[i0]||t>end)continue;rect(g,X(t)-1,114,3,5,'#e0b64a')}
 const mark=(d,c,dash)=>{const t=ms(d);if(t<H.t[i0]||t>end+DAY)return;const x=X(t),y=Y(priceAt(d));vline(g,x,c,6,120,dash);g.fillStyle=c;g.beginPath();g.moveTo(x,y-3);g.lineTo(x-6,y-13);g.lineTo(x+6,y-13);g.fill()};
 if(cur){if(old&&C.cmp!=='0')mark(old.date,'#ffffff',[2,4]);mark(cur.date,'#9887ef',[4,3])}
 $('uxht').textContent=(log?'Escala logarítmica. ':'')+'▼ morado: fecha del URPD. Marcas doradas: eventos.'}

function render(){if(panel.hidden)return;if(!cur){history();return}model();heads();kpis();chart();delta();sens();walls();cohortTable();ages();words();history();tipHide()}
const redrawChart=()=>{chart();delta()};

// ---------- carga
let oldMsg='';
function status(){if(!cur)return;$('uxs').textContent=cur.sim?'EJEMPLO SIMULADO · cifras y precios inventados':'REAL · '+(conf.src==='brk'?'tu BRK':'bitview.space')+' · día '+cur.date+(cur.height?' · bloque '+nf(cur.height):'')}
function fail(e){$('uxerr').hidden=false;$('uxmain').hidden=true;
 $('uxerr').innerHTML='<b>SIN DATOS</b>: no se pudo leer el URPD de '+esc(root())+' ('+esc(e.message)+'). Comprueba la conexión, la fecha o tu BRK.<p><button type="button" data-act="retry">↻ Reintentar</button> <button type="button" data-act="latest">Ir al último día</button> <button type="button" data-act="sim">Ver ejemplo simulado</button></p>';
 $('uxs').textContent='Sin datos';$('uxbox').classList.remove('busy')}
async function load(){const my=++gen;cgen++;$('uxbox').classList.add('busy');$('uxs').textContent='Cargando '+(date?fdate(date):'el último día')+'…';$('uxerr').hidden=true;tipHide();
 pressed();
 try{await loadHist();if(my!==gen)return;
  let s;if(C.src==='sim')s=simSnap(date||today());else{s=await realSnap(date,aggFor(date));if(!H&&aggBy(s.close)!==s.agg)s=await realSnap(date,aggBy(s.close))}
  if(my!==gen)return;cur=s;old=null;P=null;hov=null;$('uxmain').hidden=false;$('uxbox').classList.remove('busy');
  $('uxdate').value=cur.date;$('uxdate').min=firstDate;$('uxcd').max=$('uxdate').max=H?iso(H.t[H.t.length-1]):today();$('uxcd').min=firstDate;
  $('uxnext').disabled=!date;$('uxg').min=Math.round(cur.close*.2);$('uxg').max=Math.round(cur.close*2.5);$('uxg').step=cur.close>2000?100:cur.close>100?1:.01;$('uxg').value=cur.close;
  events();status();render();needAges(my);compare()}
 catch(e){if(my===gen){cur=null;fail(e)}}}
async function needAges(my){if(cur.ages)return;const s=cur;try{const{ages:a}=await realAges(date,s.agg,()=>my!==gen);if(my!==gen||cur!==s)return;s.ages=a;render()}catch(e){if(my===gen)$('uxat').innerHTML='<tr><td>No se pudieron leer las bandas de edad ('+esc(e.message)+'). Pulsa Actualizar.</td></tr>'}}
function cmpDate(){if(C.cmp==='d')return $('uxcd').value||null;const d=addD(cur.date,-C.cmp);return d<firstDate?firstDate:d}
async function compare(){const my=++cgen;old=null;oldMsg='';$('uxcd').hidden=C.cmp!=='d';if(!cur)return;
 if(C.cmp==='0')return render();const d=cmpDate();if(!d){oldMsg='Elige la fecha con la que comparar.';return render()}
 oldMsg='Cargando '+fdate(d)+'…';render();
 try{let s;if(C.src==='sim')s=simSnap(d);else{s=await realSnap(d,cur.agg);if(sel!==null&&!s.ages){const b=COH.ages.find(a=>a.id===sel);s.ages=[{...b,part:parse(await q(sel,d,cur.agg),cur.agg)}]}}
  if(my!==cgen)return;old=s;oldMsg='';render()}catch(e){if(my===cgen){oldMsg='No se pudo cargar esa fecha ('+e.message+').';render()}}}
async function lastBlock(){const w=$('uxlbw');w.hidden=C.src==='sim';if(w.hidden)return;$('uxlt').textContent='Consultando el último bloque…';$('uxlb').innerHTML='';
 try{const b=(await getJ('/v1/blocks',15e3))[0],e=b.extras;if(e?.totalInputs==null)throw Error('el bloque no trae entradas/salidas');const d=e.totalOutputs-e.totalInputs;
  $('uxlt').textContent='Bloque #'+b.height+' · '+nf(b.tx_count)+' tx · '+(e.pool?.name||'')+' · '+new Date(b.timestamp*1000).toLocaleTimeString(LOC());
  $('uxlb').innerHTML=[['Entradas (gastadas)',nf(e.totalInputs)],['Salidas creadas',nf(e.totalOutputs)],['Saldo neto',(d>0?'+':'')+nf(d)],['UTXO en total',e.utxoSetSize?nf(e.utxoSetSize):'sin dato']].map(([x,y])=>'<span>'+x+'<b>'+y+'</b></span>').join('')}
 catch(err){$('uxlt').textContent='No se pudo leer el último bloque ('+err.message+'). Pulsa Actualizar.'}}

// ---------- controles
function pressed(){panel.querySelectorAll('[data-k] button').forEach(b=>b.setAttribute('aria-pressed',String(C[b.parentNode.dataset.k])===b.dataset.v));
 $('uxlay').querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',!!C[b.dataset.l]));$('uxbin').value=C.bin;$('uxbin').disabled=C.xs==='log'}
function go(d){const max=H?iso(H.t[H.t.length-1]):today();date=!d||d>=max?null:d<firstDate?firstDate:d;load()}
function step(n){if(cur)go(addD(date||cur.date,n))}
function tipHide(){$('uxtip').hidden=true}
function tip(px,py){const n=M.ed.at(vOf(px));if(n<0||n>=M.N||px<L||px>L+M.pw){hov=null;tipHide();redrawChart();return}
 hov=n;redrawChart();const t=$('uxtip'),E=M.E,f=C.mode==='sup'?btc:money,s=M.sup[n],Pn=price(),row=(a,b,c)=>'<div><span'+(c?' style="color:'+c+'"':'')+'>'+a+'</span><b>'+b+'</b></div>';
 let h='<h4>'+(n===0&&M.under?'hasta '+usd(E[1]):usd(E[n])+' – '+usd(E[n+1]))+'</h4>'+row(C.mode==='sup'?'BTC':C.mode==='rea'?'Realizado':'No realizado',f(M.tot[n]))+row('Del total',pct(Math.abs(M.tot[n]),Math.abs(M.total),2));
 M.keys.forEach((k,i)=>{const v=M.st[i][n];if(v&&M.keys.length>1)h+=row('■ '+k,f(v),M.cols[i])});
 if(C.mode!=='unr')h+=row('Acumulado hasta aquí',nf(100*M.cum[n],1)+' %');
 if(s){const c=M.rc[n]/s;h+=row('Coste medio',usd(c))+row('Frente al precio',sgn(100*(c/Pn-1),x=>nf(x,1)+' %'))+row(c<=Pn?'Ganancia':'Pérdida',money(s*Pn-M.rc[n]),c<=Pn?PROFIT:LOSS)}
 if(M.prev)h+=row('Cambio',sgn(M.tot[n]-M.prev[n],f));
 t.innerHTML=h;t.hidden=false;const bw=$('uxbox').clientWidth,tw=t.offsetWidth;t.style.left=clamp(px+14+tw>bw?px-tw-14:px+14,0,bw-tw)+'px';t.style.top=clamp(py-20,0,Math.max(0,$('uxu').clientHeight-t.offsetHeight))+'px'}
function zoom(k,at){if(!cur)return;let a=M.a,b=M.b;const lg=C.xs==='log',f=v=>lg?Math.log(v):v,inv=v=>lg?Math.exp(v):v,c=f(at??clamp(price(),a||.1,b));
 let na=inv(c-(c-f(a))*k),nb=inv(c+(f(b)-c)*k);const[fa,fb]=autoRange();na=Math.max(lg?fa:0,na);nb=Math.min(Math.max(fb*1.6,price()*3),nb);
 if(nb-na<(lg?na*.02:Math.min(2000,cur.close*.04)))return;view=[na,nb];hov=null;tipHide();model();redrawChart()}
const resetZoom=()=>{view=null;if(cur){hov=null;tipHide();model();redrawChart()}};
const cv=$('uxu'),pts=new Map();let pinch=0;
const xy=e=>{const r=cv.getBoundingClientRect();return[e.clientX-r.left,e.clientY-r.top]};
cv.addEventListener('pointerdown',e=>{if(!cur)return;cv.setPointerCapture(e.pointerId);const[x,y]=xy(e);pts.set(e.pointerId,x);
 if(pts.size===2){drag=null;const[a,b]=[...pts.values()];pinch=Math.abs(a-b);tipHide();return}
 if(e.pointerType==='mouse'){if(e.button)return;drag={x0:clamp(x,L,L+M.pw),x1:x,sel:true}}else tip(x,y)});
cv.addEventListener('pointermove',e=>{if(!cur)return;const[x,y]=xy(e);if(pts.has(e.pointerId))pts.set(e.pointerId,x);
 if(pts.size===2){const[a,b]=[...pts.values()],d=Math.abs(a-b);if(d>8&&pinch>8)zoom(clamp(pinch/d,.8,1.25),vOf((a+b)/2));pinch=d;return}
 if(drag){drag.x1=clamp(x,L,L+M.pw);if(Math.abs(drag.x1-drag.x0)>4){tipHide();chart();return}}
 tip(x,y)});
const up=e=>{pts.delete(e.pointerId);pinch=0;if(e.type==='pointercancel'&&cur){hov=null;tipHide();redrawChart()}if(!drag)return;const d=drag;drag=null;
 if(e.type==='pointerup'&&Math.abs(d.x1-d.x0)>8){const a=vOf(Math.min(d.x0,d.x1)),b=vOf(Math.max(d.x0,d.x1));if(b-a>(C.xs==='log'?a*.02:Math.min(2000,cur.close*.04))){view=[a,b];hov=null;model()}}redrawChart()};
cv.addEventListener('pointerup',up);cv.addEventListener('pointercancel',up);
cv.addEventListener('pointerleave',e=>{if(e.pointerType==='mouse'&&!drag){hov=null;tipHide();redrawChart()}});
cv.addEventListener('dblclick',resetZoom);
cv.addEventListener('wheel',e=>{if(!cur||!(e.ctrlKey||e.metaKey||e.shiftKey))return;e.preventDefault();zoom(Math.exp((e.deltaY||e.deltaX)*.0015),vOf(xy(e)[0]))},{passive:false});
const hcv=$('uxh');let hdown=false;
const hDate=e=>{const r=hcv.getBoundingClientRect(),f=clamp((e.clientX-r.left-Hg.x0)/Hg.w,0,1);return iso(Hg.t0+f*(Hg.end-Hg.t0))};
hcv.addEventListener('pointerdown',()=>hdown=true);
hcv.addEventListener('pointermove',e=>{if(!H||!Hg)return;const d=hDate(e);$('uxht').textContent=fdate(d)+' · '+usd(priceAt(d))+' · toca para cargar ese día'});
hcv.addEventListener('pointerup',e=>{if(hdown&&H&&Hg)go(hDate(e));hdown=false});
hcv.addEventListener('pointercancel',()=>hdown=false);
$('uxa').onclick=e=>{if(!cur?.ages)return;const r=e.target.getBoundingClientRect(),i=Math.floor((e.clientX-r.left-44)/((r.width-48)/cur.ages.length));if(cur.ages[i])pick(cur.ages[i].id)};
function pick(id){sel=sel===id?null:id;if(C.cmp!=='0')compare();else render()}
panel.addEventListener('click',e=>{const t=e.target,b=t.closest('button'),tr=t.closest('tr.click');
 if(b){const k=b.parentNode.dataset.k;
  if(k){const v=b.dataset.v;if(C[k]===v&&k!=='cmp')return;C[k]=v;save();pressed();
   if(k==='src'){H=null;date=null;view=null;sel=null;cur=null;load();lastBlock()}
   else if(k==='xs'){view=null;C.src==='sim'?render():load()}
   else if(k==='cmp')compare();else if(k==='pr')history();else render();return}
  if(b.dataset.l){C[b.dataset.l]=!C[b.dataset.l];save();pressed();render();return}
  if(b.dataset.act==='retry'){cache.clear();load()}else if(b.dataset.act==='latest')go(null);else if(b.dataset.act==='sim'){C.src='sim';H=null;view=null;sel=null;load();lastBlock()}
  if(b.id==='uxunsel')pick(sel);return}
 if(tr&&cur){const d=tr.dataset;if('p'in d){P=d.p?+d.p:null;$('uxg').value=price();render()}else if(d.id)pick(d.id);else if(d.a){view=[Math.max(C.xs==='log'?.1:0,d.a*.8),d.b*1.2];render();cv.scrollIntoView({block:'center',behavior:'smooth'})}}});
$('uxprev').onclick=()=>step(-1);$('uxnext').onclick=()=>step(1);$('uxlast').onclick=()=>go(null);
$('uxdate').onchange=e=>{if(/^\d{4}-/.test(e.target.value)&&e.target.value>='2009')go(e.target.value)};
$('uxev').onchange=e=>{const v=e.target.value;if(v)go(v==='last'?null:v)};
$('uxcd').onchange=compare;
$('uxbin').onchange=e=>{C.bin=+e.target.value;save();hov=null;render()};
$('uxg').oninput=e=>{P=+e.target.value;render()};
$('uxvr').onclick=()=>{P=null;$('uxg').value=cur.close;render()};
$('uxzi').onclick=()=>zoom(.6);$('uxzo').onclick=()=>zoom(1/.6);$('uxza').onclick=resetZoom;
$('uxzn').onclick=()=>{if(!cur)return;view=[price()*.6,price()*1.4];hov=null;model();redrawChart()};
function download(name,blob){const u=URL.createObjectURL(blob),a=document.createElement('a');a.href=u;a.download=name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),2000)}
$('uxpng').onclick=()=>{if(!cur)return;const s=$('uxu'),d=s.width/s.clientWidth,o=document.createElement('canvas');o.width=s.width;o.height=s.height+74*d;const g=o.getContext('2d');g.fillStyle='#0f1626';g.fillRect(0,0,o.width,o.height);g.scale(d,d);const W=s.clientWidth;
 g.font='700 14px "Courier New",monospace';text(g,$('uxtitle').textContent,W/2,20,'#e9e3d0');g.font='11px "Courier New",monospace';text(g,$('uxsum').textContent.replace(/(En |In )/g,'  ·  $1'),W/2,40,'#c6ccda');
 let x=12;M.keys.forEach((k,i)=>{rect(g,x,52,9,9,M.cols[i]);text(g,k,x+13,60,'#c6ccda','left');x+=g.measureText(k).width+28});text(g,$('uxs').textContent,W-8,71,'#9aa3b8','right');
 g.setTransform(1,0,0,1,0,0);g.drawImage(s,0,74*d);o.toBlob(b=>b&&download('urpd-'+cur.date+'.png',b))};
$('uxcsv').onclick=()=>{if(!cur)return;const Pn=price(),head=['precio_desde','precio_hasta','btc','realizado_usd','no_realizado_usd'];let csv='# URPD '+cur.date+(cur.sim?' (EJEMPLO SIMULADO)':'')+' · precio '+Pn.toFixed(2)+'\n'+head.join(',')+',btc_corto,btc_largo\n';
 const s=new Float64Array(M.N),l=new Float64Array(M.N);binPart(cur.sth,M.ed,M.N,Pn,(n,v,i)=>s[n]+=cur.sth.s[i],M.under);binPart(cur.lth,M.ed,M.N,Pn,(n,v,i)=>l[n]+=cur.lth.s[i],M.under);
 for(let n=0;n<M.N;n++)csv+=[M.E[n],M.E[n+1],M.sup[n],M.rc[n],M.sup[n]*Pn-M.rc[n],s[n],l[n]].map(v=>+v.toFixed(4)).join(',')+'\n';
 download('urpd-'+cur.date+'.csv',new Blob([csv],{type:'text/csv'}))};
const close=()=>{panel.hidden=true;$('uxb').focus?.()};
$('uxb').onclick=()=>{menu(false);hide();panel.hidden=false;panel.scrollTop=0;pressed();if(!cur||(!date&&C.src==='real'))load();else render();lastBlock();$('uxx').focus({preventScroll:true})};
$('uxx').onclick=close;$('uxr').onclick=()=>{cache.clear();H=null;load();lastBlock()};
addEventListener('keydown',e=>{if(panel.hidden)return;if(e.key==='Escape')return close();
 if(/INPUT|SELECT|TEXTAREA/.test(e.target.tagName))return;if(e.key==='ArrowLeft'){e.preventDefault();step(e.shiftKey?-30:-1)}else if(e.key==='ArrowRight'&&date){e.preventDefault();step(e.shiftKey?30:1)}});
let rz=0;addEventListener('resize',()=>{clearTimeout(rz);rz=setTimeout(()=>{if(!panel.hidden&&cur)render()},120)});
})();</script>
<style>
#ui #mp{display:none;position:absolute;bottom:calc(100% + 8px);left:50%;transform:translateX(-50%);z-index:34;width:min(360px,calc(100vw - 16px));max-height:calc(100vh - 110px);overflow:auto;box-sizing:border-box;padding:4px 12px 14px;background:rgba(8,12,22,.96);border:2px solid #d9a441;border-radius:12px;font:700 12px "Courier New",monospace}
#ui.open #mp{display:block}
#mp h4{margin:10px 0 6px;font-size:11px;color:#8dffd0}
#mp .g{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
#mp button{position:static!important;width:auto;height:auto;min-height:40px;margin:0;border-radius:8px;justify-content:center;font-size:12px}
#mp [hidden]{display:none!important}
#mp #sb{position:static;width:auto}
#mp #dn::after{content:" luz";font-size:12px}
#mp #dn{display:flex;align-items:center;justify-content:center;gap:5px}
#mn[data-mode]::after{content:" · " attr(data-mode);font-size:10px;opacity:.8}
#h{left:50%!important;transform:translateX(-50%)!important;max-width:calc(100% - 24px)!important;width:max-content;text-align:center!important}
</style>
<script>(()=>{const $=i=>document.getElementById(i),p=document.createElement('div');p.id='mp';
const views=[...document.querySelectorAll('#ui [data-f]')];
[['Datos',['dm','rf','pbb']],['Buscar en la cadena',['sb']],['Vistas',[...views,'bk']],['Animación',['pz','st','vl']],['Pantalla',['hb','dn']],['Información',['rm','uxb']]].forEach(([t,list])=>{
 const h=document.createElement('h4'),d=document.createElement('div');h.textContent=t;if(t!=='Buscar en la cadena')d.className='g';
 list.forEach(x=>{const e=typeof x==='string'?$(x):x;if(e)d.appendChild(e)});p.append(h,d)});
$('ui').appendChild(p);
const close=()=>{if($('ui').classList.contains('open'))$('mn').click()};
p.addEventListener('click',e=>{const b=e.target.closest('button');if(b&&!['dn','vl','rf','hb'].includes(b.id)&&!b.dataset.f)close()});
document.querySelector('canvas').addEventListener('pointerdown',close);
addEventListener('keydown',e=>{if(e.key==='Escape')close()});
const mode=()=>{$('mn').dataset.mode=$('dmt').textContent+(dataMode!=='sim'&&RT.err?' · sin conexión':'')};mode();setInterval(mode,800)})();</script>

<script>(()=>{
const D=new Map([["Bitcoin Core directo (mi nodo)", "Bitcoin Core direct (my node)"], ["Configuración de Bitcoin Core (Windows)", "Bitcoin Core configuration (Windows)"], ["1. En bitcoin.conf (Bitcoin-Qt: Configuración → Opciones → Abrir archivo de configuración) añade:", "1. In bitcoin.conf (Bitcoin-Qt: Settings → Options → Open Configuration File) add:"], ["No pongas rpcuser ni rpcpassword: el puente usa el archivo .cookie. txindex exige un nodo sin poda; con poda, quita txindex y txospenderindex.", "Do not set rpcuser or rpcpassword: the bridge uses the .cookie file. txindex needs an unpruned node; if pruned, remove txindex and txospenderindex."], ["2. Reinicia Bitcoin Core y espera a que termine de indexar.", "2. Restart Bitcoin Core and wait for indexing to finish."], ["3. Haz doble clic en pentagono240.bat (lleva dentro la página y el puente) y usa la página que se abre en http://localhost:8400.", "3. Double-click pentagono240.bat (it contains both the page and the bridge) and use the page that opens at http://localhost:8400."], ["Bitcoin Core no indexa direcciones. Busca por txid o número de cofre.", "Bitcoin Core does not index addresses. Search by txid or chest number."], ["Bitcoin Core local, cada 15 s", "local Bitcoin Core, every 15 s"], ["sincronizando: faltan", "syncing: missing"],["Usuarios", "Users"], ["Comerciantes", "Merchants"], ["Investigadores", "Researchers"], ["Plancton", "Plankton"], ["Sardina", "Sardine"], ["Medusa", "Jellyfish"], ["Tortuga", "Turtle"], ["Delfín", "Dolphin"], ["Tiburón", "Shark"], ["Ballena", "Whale"], ["GRANDE", "LARGE"], ["MEDIA", "MEDIUM"], ["YA GASTADA ✗", "ALREADY SPENT ✗"], ["FIRMA NO VÁLIDA ✗", "INVALID SIGNATURE ✗"], ["· EXISTE ✓", "· EXISTS ✓"], ["ENTRADAS EN EL SET ✓", "INPUTS IN THE SET ✓"], ["+ NUEVA SALIDA", "+ NEW OUTPUT"], ["· SIN GASTAR ✓", "· UNSPENT ✓"], ["· RECIÉN CREADA", "· JUST CREATED"], ["HUECO · YA GASTADA", "GAP · ALREADY SPENT"], ["Prensa", "Press"], ["Desarrolladores", "Developers"], ["REGLAS DEL NODO", "NODE RULES"], ["PRUEBA DE TRABAJO", "PROOF OF WORK"], ["FIRMAS Y GASTOS", "SIGNATURES AND SPENDS"], ["EMISIÓN Y PESO", "ISSUANCE AND WEIGHT"], ["GRANDES", "LARGE"], ["MEDIAS", "MEDIUM"], ["COINBASE BLOQUEADAS", "LOCKED COINBASE"], ["mucho valor", "high value"], ["valor medio", "medium value"], ["SALA UTXO", "UTXO ROOM"], ["salidas aún sin gastar", "still unspent outputs"], ["ÍNDICE", "INDEX"], ["EJEMPLO SIMULADO", "SIMULATED EXAMPLE"], ["COMPROBANDO…", "CHECKING…"], ["✗ ENTRADA YA GASTADA", "✗ INPUT ALREADY SPENT"], ["✓ ENTRADA SIN GASTAR", "✓ UNSPENT INPUT"], ["✗ FIRMA NO VÁLIDA", "✗ INVALID SIGNATURE"], ["RECHAZADA: DOBLE GASTO", "REJECTED: DOUBLE SPEND"], ["RECHAZADA", "REJECTED"], ["CONTROL DE TX", "TX CHECK"], ["SIN DATOS", "NO DATA"], ["CONTROL DE TX #", "TX CHECK #"], ["último bloque minado", "last mined block"], ["ENTRADAS", "INPUTS"], ["SET UTXO", "UTXO SET"], ["¿cada entrada está en el set UTXO?", "is every input in the UTXO set?"], ["✓ todas estaban en el set UTXO", "✓ all were in the UTXO set"], ["INFO UTXO", "UTXO INFO"], ["✓ FIRMA CORRECTA", "✓ VALID SIGNATURE"], ["VÁLIDAS", "VALID"], ["ESPERANDO TX", "WAITING FOR TX"], ["ESTADO UTXO", "UTXO STATE"], ["ESPERANDO BLOQUE", "WAITING FOR BLOCK"], ["ESPERANDO DATOS", "WAITING FOR DATA"], ["BLOQUE #", "BLOCK #"], ["entradas (gastadas)", "inputs (spent)"], ["salidas creadas", "outputs created"], ["UTXO en total", "total UTXOs"], ["REPORTE APLICADO", "REPORT APPLIED"], ["HASHRATE TOTAL DE LA RED", "TOTAL NETWORK HASHRATE"], ["EJEMPLO · SIN CONEXIÓN", "EXAMPLE · OFFLINE"], ["ESPERANDO CONEXIÓN", "WAITING FOR CONNECTION"], ["TODA", "ALL"], ["TELÉGRAFO", "TELEGRAPH"], ["GENERADOR", "GENERATOR"], ["SALA ASIC", "ASIC ROOM"], ["CARBÓN → VAPOR → ELECTRICIDAD", "COAL → STEAM → ELECTRICITY"], ["REPARANDO", "REPAIRING"], ["ÚLTIMO BLOQUE #", "LAST BLOCK #"], ["✓ HASH VÁLIDO", "✓ VALID HASH"], ["✗ NO CUMPLE", "✗ DOES NOT MEET"], ["ESPERANDO PLANTILLA", "WAITING FOR TEMPLATE"], ["SELLANDO BLOQUE #", "SEALING BLOCK #"], ["LONJA DE TRANSACCIONES", "TRANSACTION MARKET"], ["PLANTILLA vB ·", "TEMPLATE vB ·"], ["% de", "% of"], ["CABE", "FITS"], ["COMISIONES", "FEES"], ["REPORTE #", "REPORT #"], ["RAÍZ ·", "ROOT ·"], ["− ENTRADAS", "− INPUTS"], ["+ SALIDAS", "+ OUTPUTS"], ["BLOQUEADA 100 BL.", "LOCKED 100 BL."], ["EL REPORTE", "THE REPORT"], ["EN EL COFRE", "IN THE CHEST"], ["SELLADO", "SEALED"], ["A SALA UTXO", "TO UTXO ROOM"], ["APLICADO", "APPLIED"], ["PRENSA DE SELLO", "CRYPTOGRAPHIC"], ["CRIPTOGRÁFICO", "SEAL PRESS"], ["¡SELLADO!", "SEALED!"], ["Red de nodos", "Node network"], ["Prensa de sello criptográfico", "Cryptographic seal press"], ["Cadena", "Chain"], ["1/6 · ELEGIR Y PESAR", "1/6 · PICK AND WEIGH"], ["muestra:", "sample:"], ["· bloque real:", "· real block:"], ["vB · cada tx deja su ficha de fee", "vB · each tx leaves its fee token"], ["2/6 · ARMAR REPORTE CAJA", "2/6 · BUILD THE REPORT BOX"], ["cabecera + vale coinbase sin cobrar", "header + uncashed coinbase voucher"], ["3/6 · ENGANCHAR HASH ANTERIOR", "3/6 · HOOK PREVIOUS HASH"], ["plantilla fijada · prev", "template fixed · prev"], ["4/6 · MINAR (reconstrucción)", "4/6 · MINE (replay)"], ["ya estaba minado · nonce real", "already mined · real nonce"], ["4/6 · MINAR", "4/6 · MINE"], ["… no", "… no"], ["5/6 · NONCE VÁLIDO Y PRENSA", "5/6 · VALID NONCE AND PRESS"], ["· el vale ya vale", "· the voucher now counts"], ["6/6 · PROPAGAR Y MUTAR UTXO", "6/6 · PROPAGATE AND UPDATE UTXO"], ["cofre a la cadena · diff al estado UTXO", "chest to the chain · diff to UTXO state"], ["NODO", "NODE"], ["PRÓXIMOS BLOQUES ·", "NEXT BLOCKS ·"], ["▶ Seguir", "▶ Resume"], ["⏸ Pausa", "⏸ Pause"], ["El nodo comprueba cada tx contra el set UTXO", "The node checks each tx against the UTXO set"], ["y llena el bloque hasta su límite de tamaño.", "and fills the block up to its size limit."], ["Ejemplo: esta tx no cumple las reglas.", "Example: this tx breaks the rules."], ["No entra en el bloque ni paga comisión.", "It doesn’t enter the block or pay a fee."], ["Con las tx elegidas se arma la plantilla:", "The chosen txs make up the template:"], ["cabecera y coinbase (subsidio + comisiones).", "header and coinbase (subsidy + fees)."], ["La cabecera apunta al hash anterior:", "The header points to the previous hash:"], ["así cada bloque queda enlazado a la cadena.", "so each block is linked to the chain."], ["Los ASIC varían el nonce y repiten el hash", "ASICs vary the nonce and repeat the hash"], ["hasta que quede por debajo del target.", "until it falls below the target."], ["Hash válido: cualquier nodo puede", "Valid hash: any node can"], ["comprobarlo con muy poco cálculo.", "check it with very little computation."], ["Subsidio + comisiones: un UTXO del minero", "Subsidy + fees: a miner’s UTXO"], ["que no puede gastarse hasta pasar 100 bloques.", "that can’t be spent for 100 blocks."], ["y actualiza su propio set UTXO.", "and updates its own UTXO set."], ["✕ Cerrar", "✕ Close"], ["☰ Menú", "☰ Menu"], ["🪧 Carteles:", "🪧 Signs:"], ["sí", "yes"], ["Modo sol: pasar a noche", "Sun mode: switch to night"], ["Modo luna: pasar a día", "Moon mode: switch to day"], ["SIMULADO", "SIMULATED"], ["Datos reales: volver a simulado", "Real data: back to simulated"], ["Datos simulados: pasar a modo real", "Simulated data: switch to real mode"], ["Buscar", "Search"], ["⚓ Volver al barco", "⚓ Back to the ship"], ["Cerrar", "Close"], ["No se pudo leer", "Could not read"], ["La red no encuentra ese dato. Revisa lo que has escrito.", "The network can’t find that. Check what you typed."], ["Sin conexión con la fuente de datos elegida. Revísala en el botón SIMULADO/REAL.", "No connection to the chosen data source. Check it with the SIMULATED/REAL button."], ["Cofre #", "Chest #"], ["Subiendo el cofre…", "Hauling up the chest…"], ["Este cofre es de la simulación: ese bloque todavía no existe en la red.", "This chest is from the simulation: that block doesn’t exist on the network yet."], ["días", "days"], ["minado por", "mined by"], ["Cofre lleno al", "Chest filled to"], ["Cómo se llenó el cofre: comisión por peso (sat/vB)", "How the chest was filled: fee by weight (sat/vB)"], ["Midiendo las comisiones…", "Measuring fees…"], ["Mapa del bloque", "Block map"], ["Pecera viva", "Live fish tank"], ["Cargando los peces…", "Loading the fish…"], ["Espacio por comisión (sat/vB)", "Space by fee (sat/vB)"], ["Ballenas: mayores importes", "Whales: largest amounts"], ["Datos técnicos", "Technical data"], ["confirmaciones ·", "confirmations ·"], ["Peces", "Fish"], ["Comisiones", "Fees"], ["Comisión mediana", "Median fee"], ["Recompensa", "Reward"], ["subsidio + comisiones", "subsidy + fees"], ["Tamaño", "Size"], ["Rango de comisiones, de mínima a máxima (sat/vB)", "Fee range, minimum to maximum (sat/vB)"], ["Bloque anterior", "Previous block"], ["Raíz Merkle", "Merkle root"], ["Dificultad", "Difficulty"], ["Versión", "Version"], ["No ha llegado la lista completa de transacciones, así que no dibujo un gráfico engañoso.", "The full transaction list hasn’t arrived, so I won’t draw a misleading chart."], ["Este cofre no tiene comisiones que dibujar.", "This chest has no fees to draw."], ["% del peso del bloque", "% of block weight"], ["Muestra de", "Sample of"], ["Los", "The"], ["peces del cofre", "fish in the chest"], ["más", "more"], ["sin dirección", "no address"], ["Pescando la transacción…", "Fishing for the transaction…"], ["Sí", "Yes"], ["más (completas en el JSON)", "more (all in the JSON)"], ["Pez (transacción)", "Fish (transaction)"], ["Estado", "Status"], ["Confirmada en", "Confirmed in"], ["cofre #", "chest #"], ["Sin confirmar (mempool)", "Unconfirmed (mempool)"], ["Fecha del bloque", "Block date"], ["Confirmaciones", "Confirmations"], ["Hash del bloque", "Block hash"], ["Bloque previsto", "Expected block"], ["Total entradas", "Total inputs"], ["Total salidas", "Total outputs"], ["Comisión", "Fee"], ["Tarifa", "Fee rate"], ["Tarifa efectiva (CPFP)", "Effective fee rate (CPFP)"], ["Padres / hijos", "Parents / children"], ["Versión / locktime", "Version / locktime"], ["Señala RBF", "Signals RBF"], ["Entradas (", "Inputs ("], ["monedas nuevas", "new coins"], ["Script coinbase", "Coinbase script"], ["Tipo", "Type"], ["Viene de", "Comes from"], ["Salidas (", "Outputs ("], ["OP_RETURN (datos)", "OP_RETURN (data)"], ["¿Gastada?", "Spent?"], ["Sí, en", "Yes, in"], ["Lectura como texto", "Read as text"], ["Datos en bruto", "Raw data"], ["JSON de la transacción", "Transaction JSON"], ["JSON de CPFP", "CPFP JSON"], ["Buscando la wallet…", "Looking up the wallet…"], ["Saldo", "Balance"], ["Total recibido", "Total received"], ["Transacciones", "Transactions"], ["Movimientos recientes", "Recent activity"], ["El último cofre conocido es el #", "The latest known chest is #"], ["Escribe un número de cofre, un txid (64 caracteres) o una dirección de wallet.", "Type a chest number, a txid (64 characters) or a wallet address."], ["Fuente del modo real", "Real mode source"], ["mempool.space (datos públicos)", "mempool.space (public data)"], ["bitview.space (BRK público, sin nodo)", "bitview.space (public BRK, no node)"], ["Bitcoin Research Kit (mi nodo)", "Bitcoin Research Kit (my node)"], ["Dirección de BRK", "BRK address"], ["En el mismo equipo: http://localhost:3110 (con Docker, 7070). Desde el móvil: la IP del equipo, y BRK arrancado con --serverbind 0.0.0.0 (solo en tu red local).", "Same machine: http://localhost:3110 (with Docker, 7070). From a phone: the computer’s IP, with BRK started with --serverbind 0.0.0.0 (local network only)."], ["Conectar", "Connect"], ["Simulado", "Simulated"], ["MODO REAL", "REAL MODE"], ["⟳ Recarga:", "⟳ Refresh:"], ["Loading… conectando con", "Loading… connecting to"], ["No hay respuesta de", "No response from"], ["sin datos", "no data"], ["REPASO DEL BLOQUE #", "REPLAYING BLOCK #"], ["ESPERANDO EL BLOQUE #", "WAITING FOR BLOCK #"], ["tx · dibujadas", "tx · drawn"], ["· listas", "· ready"], ["SIN CONEXIÓN · datos de las", "OFFLINE · data from"], ["BRK sincronizando: faltan", "BRK syncing: missing"], ["sin WebSocket con mempool.space", "no WebSocket to mempool.space"], ["· repinta en", "· repaints in"], ["▦ Próximo bloque", "▦ Next block"], ["Próximo bloque previsto", "Expected next block"], ["Ver el barco", "See the ship"], ["esperando la plantilla", "waiting for the template"], ["entran · −", "in · −"], ["BRK local, cada 5 s", "local BRK, every 5 s"], ["bitview.space, cada 10 s", "bitview.space, every 10 s"], ["mempool.space en vivo", "mempool.space live"], ["· mediana", "· median"], ["bill.", "tn"], ["mil M", "bn"], ["<1 sem", "<1 wk"], ["1 sem–1 m", "1 wk–1 m"], ["Máximo 2011", "2011 high"], ["Máximo 2013", "2013 high"], ["Suelo 2015", "2015 low"], ["2º halving", "2nd halving"], ["Máximo 2017", "2017 high"], ["Suelo 2018", "2018 low"], ["Desplome COVID", "COVID crash"], ["3er halving", "3rd halving"], ["Máximo de abril 2021", "April 2021 high"], ["Máximo 2021", "2021 high"], ["Capitulación Luna / 3AC", "Luna / 3AC capitulation"], ["Suelo tras FTX", "Post-FTX low"], ["Estreno de los ETF", "ETF launch"], ["4º halving", "4th halving"], ["Desarme del carry del yen", "Yen carry unwind"], ["Suelo arancelario", "Tariff low"], ["Liquidaciones récord", "Record liquidations"], ["Capitulación de febrero", "February capitulation"], ["la fuente no publica cohortes URPD", "the source doesn’t publish URPD cohorts"], ["serie de precio inesperada", "unexpected price series"], ["Elegir…", "Choose…"], ["Último", "Latest"], ["Máximo histórico", "All-time high"], ["Mínimo desde el máximo", "Low since the high"], ["Resto", "Rest"], ["Corto plazo (<150 d)", "Short term (<150 d)"], ["Largo plazo (≥150 d)", "Long term (≥150 d)"], ["En ganancias", "In profit"], ["En pérdidas", "In loss"], ["Supuesto", "Assumed"], ["Precio", "Price"], ["Realizado", "Realized"], ["Coste corto", "Short-term cost"], ["Coste largo", "Long-term cost"], ["Cargando esa banda para comparar…", "Loading that band to compare…"], ["Cambio desde el", "Change since"], ["(precio entonces", "(price then"], [", hoy", ", today"], ["\">■ subió", "\">■ up"], ["\">■ bajó", "\">■ down"], ["Mayor subida en", "Biggest rise at"], ["Mayor bajada en", "Biggest drop at"], ["La línea blanca del gráfico es la fecha antigua.", "The white line on the chart is the old date."], ["Precio supuesto", "Assumed price"], ["Precio BTC", "BTC price"], ["Precio realizado", "Realized price"], ["coste medio", "average cost"], ["precio ÷ realizado", "price ÷ realized"], ["Coste corto plazo", "Short-term cost"], ["Coste largo plazo", "Long-term cost"], ["Cap. realizada", "Realized cap"], ["Distribución de la oferta", "Supply distribution"], ["Valor realizado por precio", "Realized value by price"], ["Ganancia y pérdida no realizadas", "Unrealized profit and loss"], ["Oferta total", "Total supply"], ["\">En ganancias", "\">In profit"], ["\">En pérdidas", "\">In loss"], ["% acumulado (eje derecho)", "cumulative % (right axis)"], ["✕ Quitar filtro de edad", "✕ Remove age filter"], ["Cargando bandas de edad…", "Loading age bands…"], ["Movimiento", "Move"], ["BTC que cambian", "BTC that switch"], ["No realizado neto", "Net unrealized"], ["Ahora", "Now"], ["Tramo", "Range"], ["Del precio", "From price"], ["Del total", "Of total"], ["Corto pl.", "Short t."], ["Muro arriba", "Wall above"], ["Muro abajo", "Wall below"], ["Hueco", "Gap"], ["Grupo", "Group"], ["Coste", "Cost"], ["No realizado", "Unrealized"], ["Largo (≥150 d)", "Long (≥150 d)"], ["Todos", "All"], ["Edad", "Age"], ["Coste medio", "Average cost"], ["Aislada la banda", "Band"], ["en el URPD. Tócala otra vez para quitar el filtro.", "isolated in the URPD. Tap again to remove the filter."], ["Toca una barra o una fila para aislar esa banda en el URPD.", "Tap a bar or row to isolate that age band in the URPD."], ["De cada 100 BTC, unos", "Out of every 100 BTC, about"], ["se movieron por última vez a un precio igual o menor que", "last moved at a price equal to or below"], ["(están en ganancias).", "(they are in profit)."], ["El coste medio de toda la oferta es", "The average cost of the whole supply is"], [": el mercado vale", ": the market is worth"], ["veces lo que “costó”.", "times what it “cost”."], ["De media se está en pérdidas.", "On average, holders are at a loss."], ["Ganancia media moderada.", "Moderate average gain."], ["Ganancia media alta.", "High average gain."], ["Lo movido en los últimos 150 días tiene un coste medio de", "Coins moved in the last 150 days have an average cost of"], [": de media", ": on average"], ["Lo parado más de 150 días tiene un coste medio de", "Coins idle for over 150 days have an average cost of"], ["y el", "and"], ["está en ganancias.", "is in profit."], ["A ±10 % del precio se concentran", "Within ±10 % of the price sit"], ["de la oferta): es lo que cambiaría de estado con un movimiento corto.", "of supply): this is what would flip with a small move."], ["Sin histórico de precio de esta fuente.", "No price history from this source."], ["Escala logarítmica.", "Logarithmic scale."], ["▼ morado: fecha del URPD. Marcas doradas: eventos.", "▼ purple: URPD date. Gold marks: events."], ["EJEMPLO SIMULADO · cifras y precios inventados", "SIMULATED EXAMPLE · made-up figures and prices"], ["tu BRK", "your BRK"], ["· día", "· day"], ["· bloque", "· block"], [": no se pudo leer el URPD de", ": could not read the URPD from"], ["). Comprueba la conexión, la fecha o tu BRK.", "). Check the connection, the date or your BRK."], ["↻ Reintentar", "↻ Retry"], ["Ir al último día", "Go to latest day"], ["Ver ejemplo simulado", "See simulated example"], ["Sin datos", "No data"], ["Cargando", "Loading"], ["el último día", "the latest day"], ["No se pudieron leer las bandas de edad (", "Could not read the age bands ("], ["). Pulsa Actualizar.", "). Press Refresh."], ["Elige la fecha con la que comparar.", "Choose the date to compare with."], ["No se pudo cargar esa fecha (", "Could not load that date ("], ["Consultando el último bloque…", "Checking the latest block…"], ["el bloque no trae entradas/salidas", "the block has no inputs/outputs"], ["Bloque #", "Block #"], ["Entradas (gastadas)", "Inputs (spent)"], ["Salidas creadas", "Outputs created"], ["Saldo neto", "Net balance"], ["sin dato", "no data"], ["No se pudo leer el último bloque (", "Could not read the latest block ("], ["Acumulado hasta aquí", "Cumulative up to here"], ["Frente al precio", "Versus price"], ["Ganancia", "Profit"], ["Pérdida", "Loss"], ["Cambio", "Change"], ["· toca para cargar ese día", "· tap to load that day"], ["(EJEMPLO SIMULADO)", "(SIMULATED EXAMPLE)"], ["· precio", "· price"], ["Datos", "Data"], ["Buscar en la cadena", "Search the chain"], ["Vistas", "Views"], ["Animación", "Animation"], ["Pantalla", "Display"], ["Información", "Information"], ["· sin conexión", "· offline"], ["Bitcoin · El barco que ancla el pasado", "Bitcoin · The ship that anchors the past"], ["Arrastra y pellizca para explorar · Menú para ver más", "Drag and pinch to explore · Menu for more"], ["Sin datos de BRK. La escena no inventa transacciones ni bloques mientras espera.", "No data from BRK. The scene doesn’t invent transactions or blocks while waiting."], ["🌌 Todo", "🌌 All"], ["🔥 Calderas", "🔥 Boilers"], ["🐟 Red", "🐟 Net"], ["🔒 Bloque", "🔒 Block"], ["⛓ Cadena", "⛓ Chain"], ["🧱 Rastro", "🧱 Trail"], ["📡 Nodos", "📡 Nodes"], ["🛟 Boyas", "🛟 Buoys"], ["🪧 Cartel", "🪧 Sign"], ["Léeme", "Read me"], ["⏭ Paso", "⏭ Step"], ["Léeme · qué es cada cosa en la escena", "Read me · what each thing in the scene is"], ["Esta escena muestra qué hace un nodo de Bitcoin: recibe transacciones, las comprueba, forma un bloque y actualiza su estado. Es una maqueta: tamaños y tiempos están comprimidos y no valida firmas ni calcula hashes.", "This scene shows what a Bitcoin node does: it receives transactions, checks them, forms a block and updates its state. It is a model: sizes and times are compressed, and it doesn’t validate signatures or compute hashes."], ["La red", "The network"], ["Sin centro", "No center"], ["— miles de nodos se conectan entre pares. Cada uno habla con unos pocos vecinos, comprueba por su cuenta lo que recibe y lo reenvía. Nadie da órdenes.", "— thousands of nodes connect peer to peer. Each talks to a few neighbors, checks what it receives on its own and relays it. Nobody gives orders."], ["Cómo viaja una tx", "How a tx travels"], ["— una cartera la firma y la entrega a un nodo. Este la valida, la guarda en su mempool (la sala de espera) y la anuncia a sus vecinos.", "— a wallet signs it and hands it to a node, which validates it, keeps it in its mempool (the waiting room) and announces it to its neighbors."], ["Cómo viaja un bloque", "How a block travels"], ["— un minero encuentra un hash válido y lo difunde. Cada nodo lo verifica, borra de su mempool las tx incluidas, actualiza las monedas sin gastar y lo reenvía.", "— a miner finds a valid hash and broadcasts it. Each node verifies it, removes the included txs from its mempool, updates the unspent coins and relays it."], ["Barcos a popa", "Ships astern"], ["— los tres barcos pequeños son otros nodos, unidos a la antena y entre sí. Se ven enteros en Menú → 📡 Nodos.", "— the three small ships are other nodes, linked to the antenna and each other. See them in full at Menu → 📡 Nodes."], ["Señales", "Signals"], ["La animación: un ciclo de 24 segundos", "The animation: a 24-second cycle"], ["Elegir y pesar", "Pick and weigh"], ["(0–9,6 s): el nodo consulta el set UTXO, suelta en el mar las tx que no valen y pesa las elegidas hasta llenar 6.000 vB (un bloque real admite cerca de 1.000.000 vB).", "(0–9.6 s): the node checks the UTXO set, drops invalid txs into the sea and weighs the chosen ones up to 6,000 vB (a real block holds about 1,000,000 vB)."], ["Reporte caja", "Report box"], ["(9,6–14,3 s): se anotan cabecera y coinbase, la tx que crea el subsidio (3,125 BTC) y recoge las comisiones.", "(9.6–14.3 s): header and coinbase are recorded; coinbase is the tx that creates the subsidy (3.125 BTC) and collects the fees."], ["Hash anterior", "Previous hash"], ["Minar", "Mine"], ["Sello", "Seal"], ["(19,2–21,9 s): aparece un hash válido, baja la prensa y el pool ganador anota su recompensa.", "(19.2–21.9 s): a valid hash appears, the press comes down and the winning pool records its reward."], ["Propagar", "Propagate"], ["(21,9–24 s): el cofre cae al mar, la antena emite, los nodos aceptan y el set UTXO cambia.", "(21.9–24 s): the chest drops into the sea, the antenna broadcasts, nodes accept and the UTXO set changes."], ["Modo REAL", "REAL mode"], ["Fuente", "Source"], ["Al llegar un bloque", "When a block arrives"], ["— unos 7 s después de conectar se repasa el último, y luego cada bloque nuevo. El ciclo de 24 s se repite con una muestra de sus tx (unas 24). Ese bloque ya está minado: los nonces y el golpe de prensa son una reconstrucción.", "— about 7 s after connecting, the latest one is replayed, then each new block. The 24 s cycle repeats with a sample of its txs (about 24). That block is already mined: nonces and the press strike are a reconstruction."], ["Qué es real", "What is real"], ["— altura, pool, número de tx, comisiones totales, entradas y salidas del bloque, y la previsión de la mempool. El movimiento de peces, personas y barcos es ilustrativo.", "— height, pool, tx count, total fees, block inputs and outputs, and the mempool forecast. Movement of fish, people and ships is illustrative."], ["Marcador", "Scoreboard"], ["⟳ Recarga", "⟳ Refresh"], ["— cada cuántos segundos (5, 10, 20 o 60) se repintan las columnas que han cambiado. No cambia la frecuencia de consulta de arriba.", "— how often (5, 10, 20 or 60 seconds) changed columns are repainted. It doesn’t change the query frequency above."], ["— mapa de las tx del siguiente bloque previsto.", "— map of the txs in the expected next block."], ["El mar y las boyas", "The sea and the buoys"], ["Criaturas", "Creatures"], ["— cada una es una tx. Junto al barco, la especie indica el tamaño: pez (menos de 400 vB), delfín (menos de 1.000), tiburón (menos de 2.000) y ballena. En las columnas hay ocho, de plancton a kraken, según la guía en pantalla.", "— each one is a tx. Next to the ship, the species shows size: fish (under 400 vB), dolphin (under 1,000), shark (under 2,000) and whale. In the columns there are eight, from plankton to kraken, per the on-screen guide."], ["Color", "Color"], ["— la comisión en sat/vB. Simulado: gris azulado menos de 6, azul 6–11, turquesa 12–19, amarillo verdoso 20–54, naranja 55–119, rojo 120 o más. REAL: 14 tramos, de violeta (menos de 0,15) a magenta (50 o más).", "— the fee in sat/vB. Simulated: grey-blue under 6, blue 6–11, turquoise 12–19, yellow-green 20–54, orange 55–119, red 120 or more. REAL: 14 bands, from violet (under 0.15) to magenta (50 or more)."], ["Red barredera", "Trawl net"], ["— sube a bordo las tx elegidas.", "— hauls the chosen txs aboard."], ["Boyas 1–10", "Buoys 1–10"], ["— cierran cada uno de los próximos bloques previstos de 1 MvB. Primero entran las tx que más pagan por vB. El número de arriba es la comisión mediana. Es una previsión, no un orden garantizado.", "— each closes one of the next expected 1 MvB blocks. Txs paying most per vB go first. The number on top is the median fee. It is a forecast, not a guaranteed order."], ["El barco, pieza a pieza", "The ship, piece by piece"], ["Barco", "Ship"], ["— un nodo que además mina. En la red real, la mayoría de nodos no minan.", "— a node that also mines. On the real network, most nodes don’t mine."], ["Antena", "Antenna"], ["— mástil rojo y blanco con parabólica, paneles, radar y baliza: la conexión con los demás nodos.", "— red and white mast with dish, panels, radar and beacon: the connection to other nodes."], ["Puente de mando", "Bridge"], ["Reglas del nodo", "Node rules"], ["— tablero que enciende prueba de trabajo, firmas y gastos, emisión y peso cuando hay bloque.", "— board that lights up proof of work, signatures and spends, issuance and weight when there is a block."], ["Foco de auditoría", "Audit spotlight"], ["— apunta a la prensa al salir un hash válido y a la cadena cuando tira de ella.", "— points at the press when a valid hash appears and at the chain when it pulls on it."], ["Cubierta", "Deck"], ["— usuarios envían tx en la lonja, comerciantes atienden la balanza e investigadores el cofre.", "— users send txs at the market, merchants run the scales and researchers watch the chest."], ["Balanza, grúa y cofre", "Scales, crane and chest"], ["— pesan la plantilla y la guardan: el cofre es el bloque.", "— weigh the template and store it: the chest is the block."], ["Prensa y TARGET", "Press and TARGET"], ["Calderas, motor y bus", "Boilers, engine and bus"], ["— carbón, vapor y dinamo dan electricidad a la sala ASIC. Representan el gasto de energía de la minería.", "— coal, steam and dynamo power the ASIC room. They represent mining’s energy use."], ["Sala ASIC", "ASIC room"], ["— máquinas que prueban nonces sin parar. Solo un pool gana cada bloque.", "— machines trying nonces nonstop. Only one pool wins each block."], ["Reparador", "Repairman"], ["— de vez en cuando arregla las calderas. Es ambientación.", "— now and then he fixes the boilers. It is just atmosphere."], ["Bajo cubierta: el set UTXO", "Below deck: the UTXO set"], ["Biblioteca", "Library"], ["Tubería azul", "Blue pipe"], ["— consulta si lo que una tx quiere gastar existe y sigue libre.", "— checks whether what a tx wants to spend exists and is still free."], ["Libros con candado", "Padlocked books"], ["— recompensas de coinbase: no pueden gastarse hasta pasar 100 bloques.", "— coinbase rewards: can’t be spent for 100 blocks."], ["La cadena y el fondo", "The chain and the seabed"], ["Cofre colgado", "Hanging chest"], ["Rastro", "Trail"], ["— bloques anteriores. Cuantos más hay encima, más caro es revertirlos.", "— earlier blocks. The more on top, the costlier to reverse them."], ["Cofres del pasado", "Chests from the past"], ["Controles", "Controls"], ["Cámara", "Camera"], ["— arrastra, pellizca o usa + y −, que quedan fuera junto a Menú. Dentro están el buscador y las vistas Todo, Calderas, Red, Bloque, Cadena, Rastro, UTXO, Boyas y Nodos.", "— drag, pinch or use + and −, next to Menu. Inside are the search box and the views All, Boilers, Net, Block, Chain, Trail, UTXO, Buoys and Nodes."], ["Tiempo", "Time"], ["— Pausa, Paso (salta y explica el siguiente momento) y ½×, para el modo simulado. El sol/luna cambia la luz.", "— Pause, Step (jumps to and explains the next moment) and ½×, for simulated mode. Sun/moon changes the light."], ["🪧 Carteles", "🪧 Signs"], ["— en el Menú. Empiezan ocultos: paso, marcador, leyendas, guía y rótulos generales.", "— in the Menu. Hidden at first: step, scoreboard, legends, guide and general labels."], ["— reparte los bitcoins según su precio cuando se movieron por última vez (URPD). «EJEMPLO SIMULADO» significa cifras inventadas.", "— spreads bitcoins by their price when they last moved (URPD). “SIMULATED EXAMPLE” means made-up figures."], ["Actualizar", "Refresh"], ["Fecha", "Date"], ["Eventos", "Events"], ["Reales", "Real"], ["Ejemplo", "Example"], ["Modo", "Mode"], ["Oferta (BTC)", "Supply (BTC)"], ["Realizado (USD)", "Realized (USD)"], ["No realizado (USD)", "Unrealized (USD)"], ["Cohorte", "Cohort"], ["Ganancia/Pérdida", "Profit/Loss"], ["Corto/Largo", "Short/Long"], ["Eje Y", "Y axis"], ["Lineal", "Linear"], ["Eje precio", "Price axis"], ["Pasa el cursor o toca una barra. Arrastra con el ratón para ampliar un rango, doble clic para volver. En pantalla táctil, pellizca.", "Hover or tap a bar. Drag with the mouse to zoom a range, double-click to go back. On touch screens, pinch."], ["Capas", "Layers"], ["% acumulado", "cumulative %"], ["Cerca del precio", "Near price"], ["Todo", "All"], ["Exportar", "Export"], ["Comparar con", "Compare with"], ["1 año", "1 year"], ["Precio de BTC · toca para viajar a esa fecha", "BTC price · tap to travel to that date"], ["Rango", "Range"], ["¿Y si el precio fuera…?", "What if the price were…?"], ["Volver al precio real", "Back to real price"], ["Muros y huecos cerca del precio", "Walls and gaps near the price"], ["Corto plazo frente a largo plazo", "Short term vs long term"], ["Corte en 150 días (la definición de BRK). La edad no dice quién es el dueño.", "Cut at 150 days (BRK’s definition). Age doesn’t say who the owner is."], ["Edad de los UTXO", "UTXO age"], ["En palabras sencillas", "In plain words"], ["Último bloque: entradas y salidas", "Latest block: inputs and outputs"], ["Cómo leerlo", "How to read it"], ["Oferta", "Supply"], [": cada barra cuenta los BTC cuyo último movimiento fue a un precio de ese tramo. Un movimiento no implica una compra.", ": each bar counts BTC whose last move was at a price in that range. A move doesn’t imply a purchase."], [": esos BTC valorados en dólares al precio de ese último movimiento.", ": those BTC valued in dollars at the price of that last move."], [": lo que ganarían (arriba) o perderían (abajo) al precio marcado.", ": what they would gain (up) or lose (down) at the marked price."], ["El", "The"], ["precio realizado", "realized price"], ["Media velocidad", "Half speed"], ["Día anterior", "Previous day"], ["Fecha del URPD", "URPD date"], ["Día siguiente", "Next day"], ["Eventos históricos", "Historical events"], ["Ancho de cada tramo de precio", "Width of each price range"], ["Distribución de BTC por precio de último movimiento", "BTC distribution by last-moved price"], ["Acercar", "Zoom in"], ["Alejar", "Zoom out"], ["Fecha de comparación", "Comparison date"], ["Cambio por tramo de precio", "Change by price range"], ["Histórico de precio", "Price history"], ["BTC por banda de edad", "BTC by age band"], ["entra", "in"], ["nuevas", "new"], ["empty", "empty"], ["polvo", "dust"], ["peces = muestra de", "fish = sample of"], ["saldo", "balance"], ["El bloque se propaga; cada nodo lo valida", "The block propagates; each node validates it"], ["desconocido", "unknown"], [". Pasa el cursor o toca un pez; vuelve a tocarlo para abrirlo.", ". Hover or tap a fish; tap again to open it."], ["salida", "output"], ["consultado", "checked"], ["Toca un cuadro; tócalo otra vez para abrirlo", "Tap a square; tap again to open it"], ["salen", "out"], ["netos", "net"], ["mercado", "market"], ["ganan", "gain"], ["pierden", "lose"], ["gana", "gains"], ["pierde", "loses"], ["hasta", "up to"], ["Idioma", "Language"], ["luz", "light"], ["Carteles: no", "Signs: no"], ["REAL · tu BRK", "REAL · your BRK"], ["— puntos azules y verdes: tx que van y vienen. Cuadrado dorado: un bloque. Bandera gris: en espera; amarilla: validando; verde: aceptado. En REAL, el bloque entra primero desde los nodos. Los barcos y su ritmo son una representación, no tus peers.", "— blue and green dots: txs going back and forth. Gold square: a block. Flag grey: waiting; yellow: validating; green: accepted. In REAL, the block comes in first from the nodes. The ships and their pace are a representation, not your peers."], ["(14,3–15,2 s): la cadena se engancha al cofre; la cabecera apunta al bloque previo.", "(14.3–15.2 s): the chain hooks onto the chest; the header points to the previous block."], ["(15,2–19,2 s): los ASIC prueban nonces; cada hash por encima del target se rechaza.", "(15.2–19.2 s): ASICs try nonces; every hash above the target is rejected."], ["— en Menú toca SIMULADO/REAL y elige mempool.space, bitview.space o tu BRK local. mempool.space se consulta cada 20 s y además avisa por WebSocket; bitview, cada 10 s; BRK, cada 5 s.", "— in Menu tap SIMULATED/REAL and choose mempool.space, bitview.space or your local BRK. mempool.space is queried every 20 s and also notifies by WebSocket; bitview every 10 s; BRK every 5 s."], ["— indica si espera o repite un bloque, cuántas tx hay en la mempool y en el mar, y la conexión. «Mempool» suma las tx de los bloques previstos; «dibujadas» son solo las de las 10 columnas, todas reales; «listas» indica de cuántos bloques previstos se ha recibido la lista real, que puede no ser la última. La hora es la de la última consulta.", "— shows whether it is waiting for or replaying a block, how many txs are in the mempool and in the sea, and the connection. “Mempool” adds up the txs of expected blocks; “drawn” are only those in the 10 columns, all real; “ready” says for how many expected blocks the real list has arrived, which may not be the latest. The time is that of the last query."], ["— no se dibujan tx inventadas. Cada espacio de bloque sin lista muestra «Loading» en su centro y lo quita al dibujar sus tx. Si a los 45 s no ha llegado, pone «sin datos». mempool.space las envía por WebSocket; BRK y bitview, por consulta.", "— no invented txs are drawn. Each block slot without a list shows “Loading” in its center and removes it once its txs are drawn. If it hasn’t arrived after 45 s, it shows “no data”. mempool.space sends them by WebSocket; BRK and bitview by query."], ["— BitcoinTalk, la prensa y los desarrolladores observan y opinan; las reglas las aplica cada nodo.", "— BitcoinTalk, the press and developers watch and give opinions; each node applies the rules."], ["— la pantalla compara el hash con el objetivo; la prensa marca que cumple. El sello es el propio hash.", "— the screen compares the hash with the target; the press marks that it passes. The seal is the hash itself."], ["— potencia estimada de toda la red; sin conexión muestra un ejemplo.", "— estimated power of the whole network; offline it shows an example."], ["— guarda las salidas sin gastar. Cada bloque retira libros gastados y añade nuevos; el marinero los busca. Toca un libro para enviarlo allí.", "— keeps unspent outputs. Each block removes spent books and adds new ones; the sailor looks them up. Tap a book to send him there."], ["— el bloque más reciente, con una sola confirmación; aún podría sustituirse.", "— the most recent block, with only one confirmation; it could still be replaced."], ["— arrastra a la izquierda o busca por cofre, txid o wallet; toca un cofre para ver sus tx. Por defecto lee mempool.space, también en simulado. Menú → «Volver al barco» regresa.", "— drag left or search by chest, txid or wallet; tap a chest to see its txs. By default it reads mempool.space, even in simulated mode. Menu → “Back to the ship” returns."], ["Tramos de un 4 % de ancho. Un muro es mucha oferta junta; un hueco, muy poca. Sirven para orientarse, no predicen el precio.", "Ranges 4 % wide. A wall is a lot of supply together; a gap, very little. They help with orientation and don’t predict price."], ["La línea discontinua blanca es el precio. A su izquierda hay ganancias; a su derecha, pérdidas.", "The white dashed line is the price. To its left are gains; to its right, losses."], ["es el coste medio de toda la oferta. MVRV = precio ÷ precio realizado. NUPL = ganancia neta no realizada ÷ capitalización.", "is the average cost of the whole supply. MVRV = price ÷ realized price. NUPL = net unrealized profit ÷ market cap."]]),esc=k=>k.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
const RX=new RegExp([...D.keys()].filter(k=>k.length>3).sort((a,b)=>b.length-a.length).map(k=>(/^\p{L}/u.test(k)?'(?<!\\p{L})':'')+esc(k)+(/\p{L}$/u.test(k)?'(?!\\p{L})':'')).join('|'),'gu');
const RULES=[[/hace (.+?) (?:días|days)/g,'$1 days ago'],[/(Supply distribution|Realized value by price|Unrealized profit and loss) a /g,'$1 on '],[/^entra /,'in ']];
const memo=new Map(),tr=s=>{let r=memo.get(s);if(r!==undefined)return r;const n=s.replace(/\s+/g,' ').trim();
 if(D.has(n))r=s.match(/^\s*/)[0]+D.get(n)+s.match(/\s*$/)[0];else{r=s.replace(RX,m=>D.get(m));for(const[a,b]of RULES)r=r.replace(a,b)}
 if(memo.size>4000)memo.clear();memo.set(s,r);return r};
const out=s=>LANG==='en'?tr(s):s,P=CanvasRenderingContext2D.prototype;
for(const f of['fillText','strokeText','measureText']){const o=P[f];P[f]=function(t,...a){return o.call(this,out(String(t)),...a)}}
const ATTR=['aria-label','placeholder','title','data-mode'],seen=new WeakMap();
const put=(n,key,cur,set)=>{let m=seen.get(n);if(!m)seen.set(n,m={});let e=m[key];if(!e||cur!==e.out)e=m[key]={src:cur};e.out=out(e.src);if(e.out!==cur)set(e.out)};
const skip=e=>e&&e.closest('script,style,pre,code,#lgs');
const walk=n=>{if(n.nodeType===3){if(n.nodeValue.trim()&&!skip(n.parentElement))put(n,'t',n.nodeValue,v=>n.nodeValue=v)}
 else if(n.nodeType===1&&!skip(n)){for(const a of ATTR)if(n.hasAttribute(a))put(n,a,n.getAttribute(a),v=>n.setAttribute(a,v));n.childNodes.forEach(walk)}};
new MutationObserver(l=>{for(const m of l){if(m.type==='childList')m.addedNodes.forEach(walk);else walk(m.target)}}).observe(document.body,{subtree:true,childList:true,characterData:true,attributes:true,attributeFilter:ATTR});
const title=document.title,$=i=>document.getElementById(i);
const box=document.createElement('div');box.innerHTML='<h4>Idioma</h4><div class="g" id="lgs"><button type="button" data-l="es" lang="es">Español</button><button type="button" data-l="en" lang="en">English</button></div>';
$('mp').append(...box.children);
const apply=l=>{LANG=l;try{localStorage.setItem('lang',l)}catch(e){}
 document.documentElement.lang=l;document.title=out(title);walk(document.body);
 $('lgs').querySelectorAll('button').forEach(b=>{const on=b.dataset.l===l;b.setAttribute('aria-pressed',on);b.style.borderColor=on?'#ffd23f':''});
 if(typeof UT!=='undefined')UT.cs=null;dispatchEvent(new Event('resize'))};
$('lgs').onclick=e=>{const b=e.target.closest('button');if(b){e.stopPropagation();apply(b.dataset.l)}};
apply(LANG)})();</script>
<style>html[lang=en] #mp #dn::after{content:" light"}</style>
<script>
(()=>{
const $=i=>document.getElementById(i);
let v={};try{v=JSON.parse(localStorage.getItem('barco-inicio'))||{}}catch(e){}
const OP={
sim:['Simulado','Datos inventados. No necesita internet ni nodo.'],
mempool:['mempool.space','Datos reales públicos. Solo necesitas internet.'],
bitview:['bitview.space','BRK público, sin nodo propio. Solo necesitas internet.'],
brk:['BRK local','1. Abre Bitcoin Core y después BRK.<br>2. En este PC: http://localhost:3110 (Docker: http://localhost:7070).<br>3. En otro equipo: http://IP:3110, con BRK iniciado con --serverbind 0.0.0.0.'],
core:['Nodo local (Bitcoin Core)','1. En bitcoin.conf pon server=1 y txindex=1, y reinicia Core.<br>2. En este PC: deja la IP vacía. La carpeta vacía se busca sola.<br>3. En otro equipo: escribe su IP, usuario y contraseña. Su bitcoin.conf necesita rpcbind=IP_del_nodo, rpcallowip=IP_de_este_PC, rpcuser y rpcpassword. Úsalo solo en tu red local.']};
const f=(k,l,p,t='text')=>`<label>${l}<input data-k="${k}" type="${t}" placeholder="${p}"></label>`;
const CAMPOS={brk:f('url','Dirección o IP de BRK','http://localhost:3110'),
core:f('carpeta','Carpeta de datos','D:\\Bitcoin')+f('ip','IP del nodo','127.0.0.1')+f('puerto','Puerto RPC','8332')+f('usuario','Usuario RPC (solo otro equipo)','')+f('clave','Contraseña RPC','','password')};
document.body.insertAdjacentHTML('beforeend','<style>#ini{position:fixed;inset:0;z-index:60;overflow:auto;padding:12px;background:#02030aee;font:12px/1.5 "Courier New",monospace;color:#e8eef8}#ini[hidden]{display:none}#ini>div{max-width:440px;margin:auto;background:#0a1220;border:2px solid #d9a441;border-radius:10px;padding:16px}#ini h2{margin:0 0 10px;color:#ffd479;font-size:17px}#ini button,#ini input{font:inherit;width:100%;box-sizing:border-box;margin:3px 0;padding:8px;border-radius:6px;border:1px solid #d9a441;background:#16243c;color:#e8eef8}#ini input{font-size:16px;background:#050b16}#ini button[aria-pressed=true]{background:#d9a441;color:#06101f}#inim{color:#ffd23f;margin:6px 0}</style><div id="ini" role="dialog" aria-label="Elegir fuente"><div><h2>¿De dónde saco los datos?</h2><div id="inio"></div><div id="inid"></div><div id="inim" role="status"></div><button id="inig">Entrar</button><button id="inix" hidden>Cancelar</button></div></div>');
let sel=OP[v.s]?v.s:'sim';
$('inio').innerHTML=Object.entries(OP).map(([k,o])=>`<button data-s="${k}">${o[0]}</button>`).join('');
function elegir(k){sel=k;$('inim').textContent='';
 for(const b of $('inio').children)b.setAttribute('aria-pressed',b.dataset.s===k);
 $('inid').innerHTML='<p>'+OP[k][1]+'</p>'+(CAMPOS[k]||'');
 for(const i of $('inid').querySelectorAll('input'))i.value=v[i.dataset.k]||''}
$('inio').onclick=e=>e.target.dataset.s&&elegir(e.target.dataset.s);
$('inid').oninput=e=>v[e.target.dataset.k]=e.target.value;
$('inig').onclick=async()=>{const s=sel,b=$('inig');b.disabled=true;$('inim').textContent='Probando la conexión…';
 try{
  if(s==='sim'){if(dataMode!=='sim')leaveReal();conf.src='mempool'}
  else{
   let url=(v.url||'http://localhost:3110').trim().replace(/\/+$/,'').replace(/\/api$/,'');if(!/^https?:\/\//.test(url))url='http://'+url;
   if(s==='core'){const{carpeta,ip,puerto,usuario,clave}=v;
    const j=await(await fetch('/nodo',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({carpeta,ip,puerto,usuario,clave})})).json();if(j.error)throw j.error}
   else{const r=await fetch((s==='brk'?url:'https://'+(s==='mempool'?'mempool.space':'bitview.space'))+'/api/blocks/tip/height',{signal:AbortSignal.timeout(10000)});if(!r.ok)throw'La fuente responde HTTP '+r.status}
   conf.src=s;if(s==='brk')conf.url=url}
  API=base()+'/api';
  try{const{clave,...g}=v;localStorage.setItem('barco-inicio',JSON.stringify({...g,s}));localStorage.setItem('barco-fuente',JSON.stringify(conf))}catch(e){}
  $('ini').hidden=true;$('inix').hidden=false;if(s!=='sim')enterReal()
 }catch(e){$('inim').textContent=typeof e==='string'?e:'No hay respuesta. Revisa la dirección y que el servicio esté abierto.'}
 b.disabled=false};
$('inix').onclick=()=>$('ini').hidden=true;
$('dm').onclick=()=>{$('ini').hidden=false;elegir(sel)};
elegir(sel);
})();
</script>
</body></html>
