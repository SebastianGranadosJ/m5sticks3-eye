# m5sticks3-eye

An eye that follows an **M5Stack StickS3**, built on [m5sticks3-touchdesigner-bridge](https://github.com/SebastianGranadosJ/m5sticks3-touchdesigner-bridge).

- **In TouchDesigner:** a ray-traced 3D eye whose gaze follows where you point the stick. It blinks on a tap, a KEY2 click or by itself, and its pupil dilates with the sound.
- **On the stick:** while recalibration is locked (hold KEY1 + KEY2 for 1 s), the stick's own screen shows a matching eye. It looks where you tilt the stick, glances when you turn it, blinks on taps and pulses its pupil with the music.
- **Possessed (both eyes):** hold **KEY1** and the whole eyeball rolls upward, turn after turn: the pupil goes over the top, the veiny back of the eye shows, and the pupil comes back from the bottom. Release it and the eye finishes the turn and looks ahead again.
- **Tear of blood (both eyes):** click **KEY1** and blood pools along the lower lid, a drop swells and breaks off, then runs down the skin in fits and starts, shrinking as it leaves a trail, and runs off the bottom of the image. The trail darkens as it dries and fades away within a few seconds.

It is also a template: a project that uses the bridge without changing it.

| TouchDesigner | Stick screen (while locked) |
|---|---|
| <img src="docs/eye_touchdesigner.png" width="480" alt="The 3D eye rendered in TouchDesigner"> | <img src="docs/eye_stick.png" width="360" alt="The eye on the StickS3's screen"> |

> [Leer en español](#español)

## What's in the repo

| Path | What it is |
|---|---|
| `bridge/` | The bridge, as a git submodule (firmware, `S3Bridge.tox`, docs) |
| `stick/` | The eye lock visual for the stick's screen (C++) |
| `platformio.ini` | Builds the bridge firmware together with `stick/` |
| `touchdesigner/eye.toe` | The TouchDesigner project: S3Bridge + `eye_demo` + `window_eye` |
| `touchdesigner/scripts/EyeDemo/glsl_eye_pixel.glsl` | The eye shader (synced into `eye.toe`) |
| `docs/` | Screenshots |

## Get it

Clone **with the submodule**:

```
git clone --recurse-submodules https://github.com/SebastianGranadosJ/m5sticks3-eye.git
```

Already cloned without it? Run `git submodule update --init`.

## 1. Flash the stick

From the repo folder, with [PlatformIO](https://platformio.org/):

```
pio run -t upload
```

This builds the bridge firmware plus the eye. Board, memory and libraries come from `bridge/firmware/platformio.ini`, so nothing is duplicated. Wi-Fi setup is the same as in the bridge (`S3-Setup` network, see the [bridge README](bridge/README.md)).

## 2. Open the TouchDesigner project

Open `touchdesigner/eye.toe`. It loads `S3Bridge` straight from `bridge/touchdesigner/S3Bridge.tox`, so a bridge update reaches this project too.

- `eye_demo` renders the eye (1280 × 720). Its **Eye** parameter page sets the gaze range (`Yawrange`, `Pitchrange`), `Mirror`, `Autoblink` and `Rollspeed` (turns per second of the possessed roll).
- `window_eye` shows it in its own window: open it from its parameters (**Open**). For full screen, set its size to your monitor and turn off borders.
- The timeline must be **playing**, or the blink and smoothing freeze.

## How the eyes move

- **TouchDesigner:** yaw = left/right, pitch = up/down, relative to where the stick pointed when yaw was last zeroed.
- **Stick:** the stick is held upright, tip up. Pointing the tip down makes the eye look down; tilting the stick to its sides makes it look sideways. The neutral pose is the one the stick has 2 s after locking. To change the mapping, edit the `tx`/`ty` lines in `stick/eye_visual.cpp`.
- **Possessed roll:** KEY1 held (the bridge's `btn/a/hold`). In TouchDesigner, `script_roll` (code in `touchdesigner/scripts/EyeDemo/script_roll_callbacks.py`) turns it into a roll that the shader applies to the whole eyeball. KEY1 hold also re-centers the yaw while the stick is unlocked, so lock it for shows.
- **Tear of blood:** KEY1 click (the bridge's `btn/a/click` counter). In TouchDesigner, `script_tear` (`touchdesigner/scripts/EyeDemo/script_tear_callbacks.py`) runs a small simulation of the drop (its weight against the skin's uneven grip, the blood it leaves behind) and the shader draws the blood in 3D by raymarching signed distance fields (SDF): a pool on the lid, a trail and a drop blended with smooth unions, so the drop hangs from the lid by a neck that thins as it breaks off. Its color comes from how far light travels through the blood (thin edges deep red, the drop nearly black), with the skin seen through it, a soft dim reflection, a soft shadow and contact darkening.

## Update the bridge

```
git submodule update --remote bridge
```

Then rebuild and flash, and commit the new `bridge` pointer.

## Make your own project

Copy this repo's layout: the bridge as a submodule, your visuals in `stick/` (each one registered with `REGISTER_LOCK_VISUAL`, see `bridge/firmware/src/visuals/README.md`), the same `platformio.ini`, and a `.toe` that loads `S3Bridge.tox` from the submodule.

## License

MIT

---

## Español

Un ojo que sigue a un **M5Stack StickS3**, hecho sobre [m5sticks3-touchdesigner-bridge](https://github.com/SebastianGranadosJ/m5sticks3-touchdesigner-bridge).

- **En TouchDesigner:** un ojo 3D que mira hacia donde apuntas el stick. Parpadea con un tap, con un clic de KEY2 o solo, y la pupila se dilata con el sonido.
- **En el stick:** mientras la recalibración está bloqueada (KEY1 + KEY2 durante 1 s), la pantalla del stick muestra un ojo parecido. Mira hacia donde inclinas el stick, mira de reojo cuando lo giras, parpadea con los taps y la pupila late con la música.
- **Poseído (en los dos ojos):** al mantener **KEY1** el globo ocular gira hacia arriba sin parar: la pupila se va por arriba, se ve la parte de atrás del ojo llena de venas y la pupila vuelve a aparecer por abajo. Al soltar termina la vuelta y vuelve a mirar al frente.
- **Lágrima de sangre (en los dos ojos):** con un click en **KEY1** la sangre se acumula en el párpado inferior, se forma una gota que se suelta y baja por la piel a tirones, achicándose porque deja un rastro, y se sale por la parte de abajo de la imagen. El rastro se oscurece al secarse y se desvanece en unos segundos.

También sirve de plantilla: un proyecto que usa el bridge sin modificarlo.

| TouchDesigner | Pantalla del stick (bloqueado) |
|---|---|
| <img src="docs/eye_touchdesigner.png" width="480" alt="El ojo 3D en TouchDesigner"> | <img src="docs/eye_stick.png" width="360" alt="El ojo en la pantalla del StickS3"> |

### Cómo empezar

1. Clona **con el submódulo**: `git clone --recurse-submodules https://github.com/SebastianGranadosJ/m5sticks3-eye.git` (si ya lo clonaste sin él: `git submodule update --init`).
2. Flashea el stick desde la carpeta del repo: `pio run -t upload`. Compila el firmware del bridge junto con el ojo. El Wi-Fi se configura igual que en el bridge (red `S3-Setup`).
3. Abre `touchdesigner/eye.toe`. Carga `S3Bridge` directamente desde el submódulo.
   - `eye_demo` dibuja el ojo. En su página **Eye** ajustas el rango de la mirada, el espejo, el parpadeo automático y la velocidad del giro poseído (`Rollspeed`).
   - `window_eye` lo muestra en una ventana aparte (botón **Open** en sus parámetros).
   - La línea de tiempo tiene que estar en **play**; si no, el parpadeo y el suavizado se congelan.

### Cómo se mueven los ojos

- **TouchDesigner:** yaw = izquierda/derecha, pitch = arriba/abajo.
- **Stick:** se sostiene vertical, con la punta hacia arriba. Al apuntar la punta hacia abajo el ojo mira hacia abajo; al inclinarlo hacia los lados mira a los lados. Para cambiarlo, edita las líneas `tx`/`ty` de `stick/eye_visual.cpp`.
- **Giro poseído:** KEY1 mantenido. Con el stick desbloqueado, mantener KEY1 también re-centra el yaw, así que para un show conviene bloquearlo.

### Actualizar el bridge

`git submodule update --remote bridge`, vuelve a compilar y flashear, y haz commit del nuevo puntero de `bridge`.
