# PipeWire Bluetooth Multipoint Fix (Español)

> [Read in English](README.md)

Solución para el cambio **multipunto Bluetooth lento o "trabado"** en Linux (**PipeWire + WirePlumber ≥ 0.5 + BlueZ**), probado en Fedora Workstation con **Huawei FreeBuds Pro 3** (y aplicable a otros audífonos con multipunto estricto como Sony, Bose, Soundcore, Jabra, etc.).

![Multipunto Bluetooth en Fedora Linux: Antes vs. Después](assets/fedora-bluetooth-multipoint.jpg)

## Por qué en Linux se siente rígido comparado con Windows

El arbitraje multipunto ocurre dentro del firmware de los audífonos. Modelos estrictos como los **Huawei FreeBuds Pro 3** aplican dos reglas:

1. **No permiten "robar" audio media-a-media:** presionar Play en el celular **no** cambia el audio si la PC todavía aparenta estar transmitiendo A2DP.
2. **Llamadas / HFP tienen prioridad absoluta sobre música/video:** si la PC abre el perfil de micrófono manos libres (HFP/SCO), el celular queda bloqueado.

Mientras Windows suspende el stream A2DP rápidamente y sincroniza el estado de pausa vía **SMTC → AVRCP**, en Linux varias opciones por defecto suelen retener la conexión:

| Causa | Qué ocurre en Linux | Solución incluida |
| :--- | :--- | :--- |
| **Retención A2DP de 5 s** | `suspend-node.lua` espera **5 s** tras pausar antes de suspender `bluez_output.*`. Mientras tanto, PipeWire mantiene `MediaTransport1` en `"active"` (`AVDTP STREAMING`). | Bajar `session.suspend-timeout-seconds` a **`1`** (o `2`) en `~bluez_output.*`. |
| **Sin señal AVRCP de pausa** | Sin `mpris-proxy`, BlueZ no expone `MediaPlayer1` y nunca avisa a los audífonos cuando pausas en Chrome, Firefox o Spotify. | Habilitar e iniciar `mpris-proxy.service`. |
| **Bloqueos por micrófono HFP** | `bluetooth.autoswitch-to-headset-profile` viene en `true`, haciendo que navegadores o apps WebRTC cambien el perfil a HFP/mSBC automáticamente. | Desactivar el *autoswitch* (`false`); aún puedes elegir HFP manualmente cuando necesites el mic. |
| **Alertas que roban el foco** | Sonidos cortos del escritorio (incluso silenciados — issue `#2900` de PipeWire) vuelven a activar `MediaTransport1` (`AVDTP_START`) y quitan el audio al celular. | Desactivar opcionalmente los sonidos de eventos en GNOME (`event-sounds = false`). |

---

## Uso rápido

Requiere **WirePlumber ≥ 0.5** (usa reglas `.conf` SPA-JSON, no scripts Lua antiguos de 0.4).

```bash
git clone https://github.com/diegoZN1/pipewire-bluetooth-multipoint.git
cd pipewire-bluetooth-multipoint

# Opcional: previsualizar cambios sin modificar tu sistema
./scripts/install.sh --dry-run

# Instalación interactiva (pregunta antes de cambiar autoswitch HFP y sonidos de GNOME)
./scripts/install.sh

# O instalación directa con los valores recomendados
./scripts/install.sh --yes
```

Para inspeccionar el estado actual (solo lectura) en cualquier momento:

```bash
./scripts/diagnose.sh
```

---

## Ajustes finos y consideraciones

* **`1` s vs `2` s (`session.suspend-timeout-seconds`):**
  * `1` s libera el canal casi al instante al pausar en Linux.
  * Si notas que al reanudar audio en la PC se recorta un poco el inicio (~200–400 ms), cámbialo a `2` ejecutando `./scripts/install.sh --timeout 2 --yes`.
* **Si necesitas usar el micrófono de los audífonos en la PC:**
  * Con `bluetooth.autoswitch-to-headset-profile = false`, ninguna app cambiará a HFP sin permiso. Cuando necesites hablar en una llamada en la PC, selecciona manualmente el perfil **Manos libres (HFP)** en Configuración → Sonido y regresa a **A2DP** al terminar.
* **Huawei AI Life (en el celular):**
  * Verifica tener **Conexión de dos dispositivos** activa. Si notas cortes con **LDAC** activo en Linux, cambia en AI Life a **Priorizar calidad de conexión** o usa **AAC/SBC** en Configuración de Sonido.

---

## Qué NO hacer (consejos comunes que rompen el multipunto)

* **NO pongas `session.suspend-timeout-seconds = 0`** en salidas Bluetooth: desactiva la suspensión para siempre y deja el transporte `"active"` bloqueando al celular.
* **NO actives `bluez5.dummy-avrcp-player = true`:** reporta `"Playing"` de forma fija aunque estés en pausa y entra en conflicto con `mpris-proxy`.

---

## Desinstalar / Revertir

El instalador guarda tu configuración previa en `~/.local/state/pipewire-bluetooth-multipoint/backup.env`. Para revertir todo:

```bash
./scripts/uninstall.sh
```

## Licencia

[MIT](LICENSE)
