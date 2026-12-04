kbs-toggler - turn KeyboardSplitter's kernel drivers on and off
===============================================================

WHY
---
KeyboardSplitter (djlastnight, v2.3) installs two things into Windows the first
time it runs, silently, from resources embedded in its own .exe:

  1. Interception - keyboard.sys and mouse.sys, registered as upper filter
     drivers on the Keyboard and Mouse device classes. They sit in the input
     path of EVERY keyboard and mouse on the machine, loaded at boot, whether
     or not KeyboardSplitter is running. The build here is dated 2012.
  2. ScpVBus - a virtual Xbox 360 controller bus (Nefarius / Scarlet.Crush),
     driver dated 2016, used to present the virtual pads.

That means a 2012 kernel filter is permanent in the input path of the machine,
even when you have not used KeyboardSplitter for months.

This tool toggles that footprint:

  KBS-ON.cmd   put the drivers back so KeyboardSplitter works
  KBS-OFF.cmd  strip the filters and remove ScpVBus so the input path is stock

Both are idempotent - running one twice is harmless.


REQUIREMENTS
------------
The machine must have run KeyboardSplitter at least once, so that
keyboard.sys / mouse.sys and their services already exist. This tool only
toggles; it does not install Interception from scratch. If the files or
services are missing, KBS-ON says so and stops.

Windows 10/11, 64-bit. Administrator rights required (where UAC is enabled you
will get a prompt; on machines with UAC set to auto-elevate, or disabled, the
window appears already elevated, with no prompt).


USAGE
-----
1. Copy the WHOLE kbs-toggler folder anywhere you like - USB stick, another
   drive, another machine. Nothing outside the folder is referenced.
2. Double-click KBS-ON.cmd or KBS-OFF.cmd.
3. Read the PASS/FAIL checklist. It is read back from the real registry,
   service and driver-store state after the change, not assumed.
4. RESTART (or shut down and power on again). A normal shutdown is enough.


ABOUT THE RESTART
-----------------
The toggle edits the class filter list in the registry:

  HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-E325-11CE-BFC1-08002BE10318}\UpperFilters
  HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96F-E325-11CE-BFC1-08002BE10318}\UpperFilters

  stock:              kbdclass            / mouclass
  with KBS drivers:   keyboard,kbdclass    / mouse,mouclass

A running filter cannot be detached without a reboot. This was verified on
Windows 11 26200: after editing UpperFilters and running
"pnputil /restart-device" on every keyboard (all reported success, all devices
healthy), the filter stayed bound - KeyboardSplitter still saw its devices.
"sc stop" is rejected for filter drivers (error 1052), so there is no live
route. One boot per toggle, and a plain shutdown counts.

Practical rhythm: run KBS-OFF after a session and shut down as usual; run
KBS-ON and restart when you next want to split input.


WHAT EACH SCRIPT CHANGES
------------------------
KBS-ON
  - UpperFilters: keyboard,kbdclass / mouse,mouclass
  - services keyboard, mouse, ScpVBus -> demand start
  - ScpVBus driver package: reinstalled from .\drivers\scpvbus if absent
  - ScpVBus device node(s): a node reporting a problem is restarted; a duplicate
    that stays failed is removed (KeyboardSplitter only needs one working node)

KBS-OFF
  - UpperFilters: kbdclass / mouclass
  - services keyboard, mouse -> disabled
  - ScpVBus driver package deleted, along with its ROOT\SYSTEM node
  - leaves keyboard.sys / mouse.sys on disk (inert)


FILES
-----
  KBS-ON.cmd, KBS-OFF.cmd     launchers (use %~dp0 - safe from any folder/drive)
  scripts\KBS-ON.ps1          the work
  scripts\KBS-OFF.ps1
  drivers\scpvbus\            ScpVBus package (inf, cat, sys) for offline restore
  logs\                       one log per run, timestamped
  backups\                    .reg export of every key touched, per run


LOGS AND ROLLBACK
-----------------
Every run writes a log and a registry backup into its own subfolder, so a
change on someone else's machine can be reviewed afterwards.

To undo manually: import the .reg files from backups\<timestamp>\ , or just run
the opposite script.


SCRIPTED / NON-INTERACTIVE USE
------------------------------
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\KBS-OFF.ps1 -NonInteractive

"-NonInteractive" skips the final "press Enter" prompt and the R-to-restart
option, and exits with code 1 on a failed precondition or refused elevation.
The launchers pass any extra arguments through, so this works too:

    KBS-OFF.cmd -NonInteractive


PROVENANCE OF THE BUNDLED SCpVBus PACKAGE
-----------------------------------------
Copied from the driver store of the machine where KeyboardSplitter had already
installed it (ScpVBus.sys 44,080 bytes, driver version 22.52.24.182, dated
2016-04-19, signer: Shaul Eizikovich, provider: Nefarius Software Solutions).
It is only used to restore a driver that KeyboardSplitter itself installed - it
is not redistributed for any other purpose. Interception (keyboard.sys /
mouse.sys) is deliberately NOT bundled: this tool assumes it is already there.
