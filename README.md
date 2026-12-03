# AI Flow Sessions

App de macOS para seguir y manejar todas tus sesiones de [Claude Code](https://claude.com/claude-code) desde una sola ventana.

- Ve de un vistazo qué sesión está trabajando, cuál terminó y cuál **te necesita** (permisos, preguntas). El ícono del Dock muestra cuántas esperan por ti.
- Abre sesiones nuevas en terminales integradas (⌘T), en vista dividida para ver varias a la vez.
- Salta a la pestaña de iTerm2 o Terminal donde corre una sesión externa.
- Arrastra archivos a la terminal, busca entre sesiones y ve el estado de git de cada proyecto.
- Las terminales sobreviven a un reinicio de la app.

> Proyecto personal. No está afiliado a Anthropic ni es un producto oficial de Claude.

## Instalar

Requisitos: macOS 14 o superior (Apple Silicon o Intel), Claude Code instalado y `jq` (viene con macOS 15; en macOS 14, `brew install jq`).

1. Descarga `AI-Flow-Sessions.zip` desde [Releases](../../releases/latest) y descomprímelo.
2. En Terminal, corre el instalador:

   ```bash
   bash ~/Downloads/"AI Flow Sessions"/install.sh
   ```

El instalador:
- copia la app a `~/Applications`;
- le quita la marca de cuarentena, porque la app no está notarizada por Apple y macOS la bloquearía al abrirla;
- registra un hook en `~/.claude/settings.json` (guarda antes un respaldo) que le avisa a la app de cada evento de Claude Code.

Las sesiones que abras **después** de instalar aparecerán en la app.

### Actualizaciones

Desde la versión 0.8 la app revisa GitHub al abrirse y cada 6 horas. Cuando hay una versión nueva te avisa con una notificación y un botón **Actualizar** en la barra lateral; también puedes buscarla en el menú *AI Flow Sessions → Buscar actualizaciones…*. Al actualizar, descarga la versión nueva, comprueba que sea esta misma app con una firma válida, se reemplaza y se vuelve a abrir. Las terminales abiertas se pueden retomar.

Si tienes la 0.7, instala la última versión a mano una vez; desde ahí se actualiza sola.

### Desinstalar

Borra `~/Applications/AI Flow Sessions.app` y la carpeta `~/.claude-sessions`. Luego quita de `~/.claude/settings.json` las entradas que apuntan a `claude-sessions-hook.sh`, o restaura el respaldo `settings.json.bak-claude-sessions-*`.

## Cómo funciona

Claude Code ejecuta `claude-sessions-hook.sh` en cada evento (inicio, prompt, uso de herramienta, notificación, fin). El hook agrega una línea a `~/.claude-sessions/events.jsonl` y la app lee ese archivo para mostrar el estado de cada sesión. No se envía nada fuera de tu Mac.

## Compilar desde el código

Necesitas Swift 6 (basta con Command Line Tools: `xcode-select --install`).

```bash
make test       # tests de SessionCore
make install    # compila y copia la app a ~/Applications
scripts/install-hooks.sh   # registra el hook del repo en Claude Code
make dist       # genera build/AI-Flow-Sessions.zip (universal)
make release NOTES="Qué cambió"   # publica la Release en GitHub; las apps instaladas la ofrecerán
```

`scripts/setup-signing.sh` (opcional, una sola vez) crea un certificado local para que macOS no vuelva a pedir permisos tras cada compilación.

## Licencia

[MIT](LICENSE)
