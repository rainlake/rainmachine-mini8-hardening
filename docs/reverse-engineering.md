# Toward a modern kernel / OpenWrt: what blocks it

The userland fix in this repo leaves kernel 3.10.32 in place. A current OpenWrt (`ath79`
supports the AR9331, and 16 MiB / 64 MB is within its limits) would need two closed pieces
replaced.

## 1. Four closed kernel modules

They live in `/lib/modules/3.10.32/` and were built 2017-06-07. Their build path shows the
vendor tree: `/indevel/rainmachine2/openwrt/build_dir/target-mips_34kc_uClibc-0.9.33.2/…`.

| module | size | license tag | what it does (from symbols and strings) |
|---|---|---|---|
| `rainmachine-valves.ko` | 33 KB | GPL v2 | platform driver `rmvalves`. Registers a **`gpiochip`**, so valves appear as `/sys/class/gpio/gpio45…`. Also: sysfs attributes `scdetected`, `nldetected`, `hwver` and a watchdog, an IRQ for short-circuit detection, a timer. Reads `/etc/valves.conf` / `/etc/valvesnew.conf` (`watchforshort`, `watchforload`, `actionforshort`, `actionforload`, `tresholdaction`, `debounceint`, `dobuzzer`, `minperiod`, `maxperiod`, `retrytime`, …) |
| `rainmachine-touch.ko` | 8 KB | GPL | I2C client at **0x44**, an input device, GPIO IRQ and wake pins, calibration from `/etc/calibration.conf` |
| `rainmachine-leds.ko` | 5 KB | GPL v2 | I2C client at **0x67**, LED class devices `rm-0…rm-15` (16 LEDs) |
| `rainmachine-rainsensor.ko` | 4.5 KB | GPL v2 | platform driver `rmsensor`. A GPIO IRQ with a debounce timer, exposed as sysfs `raindetected` |

From `mach-rainmachine.c`, which is published:
- **I2C:** bit-banged on SDA GPIO 18 / SCL GPIO 22, with a `pcf8523` RTC at 0x68.
- **Other GPIOs:** reset button GPIO 20, buzzer GPIO 12.
- **MAC address:** read from flash at `0x1f01fc00`.

**All four modules declare a GPL license** and were distributed as binaries. GPL v2 §3 entitles
recipients to the corresponding source, so asking the vendor for it is a legitimate first step
before disassembling anything.

They use only standard kernel interfaces (i2c, gpio and gpiochip, the LED class, input, sysfs,
timers), and together they are about 50 KB of MIPS code. Reimplementing them, or describing the
simple ones in a device tree with existing drivers, looks tractable. The valve driver's
short-circuit and no-load handling is the only real logic.

## 2. The app talks to hardware only through sysfs

This is the encouraging part. Strings in the app's bytecode show it uses only these paths, and
no ioctls or private `/dev` nodes:

- `/sys/class/gpio/gpio45…47+/value` (valves)
- `/sys/devices/platform/rmvalves/{scdetected,nldetected,hwver,…}`
- `/sys/devices/platform/rmsensor/raindetected`
- `/sys/class/leds/{rm-0…rm-14,water,settings,menu,home,help,control,back,rainmachine}/brightness`
- `/sys/devices/platform/ath79-spi/spi_master/spi0/spi0.0/machine_udid` (a device ID from flash)

So new drivers would only need to recreate these files, and the unmodified app wouldn't notice.
The app even ships OS back-ends for `OpenWRT`, `GenericLinux`, `Simulator` and `Android`.

## 3. The closed Python 2 app

191 `.pyc` files (Python 2.7 bytecode, which decompiles well) and one `.py`. Current OpenWrt
has no Python 2, so a modern image needs either a Python 2.7 package built for it, or a
replacement app, which would lose RainMachine's weather-based scheduling. The native cloud
client `sprinklerDaemonLinux` is uClibc-linked and would also need its libraries.

## Before any kernel or bootloader write

Attach a 3.3 V USB-TTL adapter to the serial console (`ttyATH0`, 115200) and make sure you can
reach u-boot and the root shell. Keep the `mtd0`–`mtd4` dumps from `host/backup.sh`. **mtd4
(`art`) holds the radio calibration and cannot be recreated.**
