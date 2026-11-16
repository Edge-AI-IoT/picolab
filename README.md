# picolab

The lab CLI shared by the **es101** embedded courses (AoES, EOS, …): build, flash, debug,
and monitor Pico (RP2040/RP2350) projects — showing every command it runs.

It is one bash script. No dependencies beyond the tools you already use (Pico SDK, CMake,
Ninja/Make, OpenOCD, picotool, GDB).

## Install

The default install is one shot, no prompts — link `picolab` onto your PATH and provision
the whole toolchain:

```bash
./picolab install --tools --all --yes
```

It symlinks `picolab` into `~/.local/bin`, then runs `doctor --fix --all --yes`, which sets
up everything the labs use: the Pico SDK and its submodules, the Raspberry Pi OpenOCD fork
(Debug Probe), the FreeRTOS kernel, the udev rule and the PicoGremlin logic-analyzer tools.
**picotool is only installed when no debug probe is attached** — it is what probe-free
`picolab flash --direct` drives, while on a probe bench SWD flashes and every build fetches
its own copy (setup §5).

Prefer to answer each fix yourself? Run it step by step:

```bash
./picolab install              # symlink into ~/.local/bin (once)
picolab doctor                 # check toolchain + board (green / orange / red)
picolab doctor --fix           # offer each fix, ask before running
picolab doctor --fix --all     # + OpenOCD, FreeRTOS kernel, udev rule (probe or not)
```

The **default flashing path is the Debug Probe (SWD)**. With no probe — a student at home,
just a plain Pico — the same install provisions the probe-free path: `picolab flash --direct`
over plain USB.

> Arch keeps picotool in the AUR, so `doctor --fix` builds it from source — that works even
> with CMake 4: the configure passes `-DCMAKE_POLICY_VERSION_MINIMUM=3.5`, the compatibility
> the mbedTLS bundled with older SDKs still asks for.

On Ubuntu, `doctor --fix` installs the Pico udev rule before the system's seat-access rules,
then adds the current user to `plugdev` for persistent access (including SSH and after reboot).
In a graphical session it can request administrator approval with `pkexec`; in SSH, an
administrator must approve the `sudo usermod -aG plugdev <user>` step. A normal user cannot
grant themselves USB access without administrator approval.

## Daily use

```bash
picolab init my-blink          # create a project, explained step by step
picolab build                  # cmake configure once, then compile + link -> .elf/.uf2
picolab flash                  # SWD via OpenOCD (Debug Probe / PicoGremlin)
picolab flash --direct         # no probe: upload straight over USB with picotool (--uf2: alias)
picolab monitor usb            # read USB-CDC output (or: picolab monitor probe)
picolab debug                  # GDB: step, break, inspect (needs a probe)
picolab la gui                 # PicoGremlin logic analyzer: Qt oscilloscope (or: la info/cap/stream)
picolab help                   # all commands;  picolab help env  for settings
```

`picolab flash --direct` pins the target by **USB serial** (not bus/address), so the board is
still the same one after `-f` reboots it into BOOTSEL. It stops before picotool when no
target is on USB — the probe answers picotool too (runtime reset), so picolab selects the
target itself and never flashes the debugger.

## Choosing a device (several Picos / probes)

The probe is itself an RP2350 on Raspberry Pi's USB vendor ID, so "the RP2350 on USB" is
never a safe guess. picolab lists every device with its serial and lets you choose:

```bash
picolab devices                 # probes and targets, with serial, USB port and ttyACM
picolab flash --probe 2F34      # SWD: that probe (serial, part of it, or [n])
picolab flash --direct --board 1   # probe-free: that target board
picolab monitor --probe 2F34    # that probe's UART bridge (also la)
picolab use probe 2F34          # save the choice for new commands
picolab use board 1             # ...and the target;  picolab use --clear resets both
```

Rules that keep a probe's own flash safe:

- A target is **never** a probe. A probe's serial is remembered the first time it is seen
  running, so even a probe in BOOTSEL (identical product name to a target) stays a probe.
- `--board <probe serial>` is refused: "that is the debugger, not a target".
- With several devices and no choice, picolab asks in a terminal and stops with the list
  otherwise — it never takes the first one.
- `flash --direct` pins the target by serial, then checks the image's chip family against
  that exact board.
- `doctor` reports how many probes/boards are attached and which one it checked.

The same choice can come from `PICOLAB_PROBE` / `PICOLAB_BOARD` (see below).

## Logic analyzer

The PicoGremlin's second function (the probe's `if03` CDC port). The tools live in their own
project — [picogremlin-la](https://github.com/gsebik/picogremlin-la) (GPL-3.0, its own
installer); `picolab la` just runs them on the probe it already resolved for flashing:

```bash
picolab la info                # probe identity + capability lines
picolab la cap -c 14,15 -t 14  # one-shot capture (GP16/GP17 = ch14/15) -> CSV/VCD; --plot
picolab la stream -c 0-7       # continuous stream for --seconds (rate, edges)
picolab la acap -a 0,1         # analog capture: A0/A1 = GP26/GP27 (+temp) -> CSV/VCD
picolab la acheck -a A0 --mean '1.65V±5%'   # PASS/FAIL a lab measurement (exit 1 on FAIL)
picolab la gui                 # Qt oscilloscope GUI (analog tab incl.)
picolab update la              # update the host-side LA CLI + GUI (not probe firmware)
picolab update all             # update LA, picotool and OpenOCD; asks before each
```

`picolab update all` intentionally does not change the course-pinned Pico SDK, the FreeRTOS
kernel, or probe firmware. Use `picolab upgrade [version]` only when you intend to move the
SDK pin; use the PicoGremlin project's own updater for probe firmware.

`picolab doctor --fix` installs the CLI + GUI when a PicoGremlin is attached, and
`install --tools --all --yes` provisions them probe or not (point `PICOGREMLIN_LA_SRC` at a
checkout to use its `install.sh` instead of the published one).

## Settings (environment)

| Variable | Meaning |
|---|---|
| `PICO_SDK_PATH` | Pico SDK checkout (required to build) |
| `FREERTOS_KERNEL_PATH` | FreeRTOS-Kernel checkout (for RTOS labs) |
| `PICO_BOARD` | Board type (default `pico2_w`) |
| `PICOLAB_PROBE` | Which debug probe when several are connected (serial, part of it, or `[n]`) |
| `PICOLAB_BOARD` | Which target board for `flash --direct` / `monitor usb` (same forms) |
| `SERIAL` | Force a serial device for `monitor` |
| `ADAPTER_SPEED` | SWD clock kHz (default 2000; lower if flashing fails) |
| `CMSIS_DAP_QUIRK` | 1 = one USB request at a time (default; needed by the course probe) |
| `PICOLAB_LABS` | Colon-separated lab roots (else every `src/<course>/` with Pico projects) |
| `PICOLAB_REPO` | The course repo picolab serves (else the git root of `$PWD`) |
| `PICOLAB_SDK_VERSION` | SDK release `doctor --fix` clones when none exists |
| `PICOLAB_PICOTOOL_VERSION` | picotool release to build when no SDK says which |
| `PICOLAB_LA` | Path to the `la` CLI (logic analyzer) if not on PATH / in the shared venv |
| `PICOGREMLIN_LA_SRC` | picogremlin-la checkout whose `install.sh` `doctor --fix` runs |

## Vendored vs standalone

- **Standalone (this repo):** set `PICOLAB_REPO=/path/to/course` (or `PICOLAB_LABS=…`) so
  `picolab` can find the lab projects.
- **Vendored:** a course repo may carry picolab at `tools/picolab/`; `REPO` then resolves to
  the course root automatically.

## Tests

```bash
./tests/devices.sh     # fake USB trees: probe/target selection and the never-flash-a-probe rules
```

## License

MIT — see [LICENSE](LICENSE).
