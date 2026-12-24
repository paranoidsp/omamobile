# omamobile-earphones

Battery of wireless earphones: left, right and case. A notice when they connect or the case opens, one warning when a
part falls to 20 percent, and `~/.local/state/omamobile/bluetooth-batteries.json` for the shell.

- AirPods: Apple's channel (L2CAP 0x1001); layout from the documentation of
  [LibrePods](https://github.com/kavishdevar/librepods). Its code is GPL and none of it is used here.
- OnePlus and OPPO: "enco link" (RFCOMM channel 15); layout from
  [OpoMelodyTray](https://github.com/erratos/OpoMelodyTray) (MIT or Apache-2.0), which was verified on the OnePlus Buds 4.
- Others: the single number BlueZ has, if any.

It runs as a user service in each graphical session, no root. Off: `systemctl --user mask --now omamobile-earphones`.

`omamobile-earphones record on` writes what the earphones say about the battery to
`~/.local/state/omamobile/earphones-record.log` (mode 600), to find out why a model shows nothing. Of every other message
it keeps only type and length, because those can hold names, serial numbers and the addresses of other devices. It also
notes the model, the services and the state, codec and volume of the music link. It is off unless switched on, and stops a
day after the first message or at 20 MB. The record of version 0.1.0 held all messages whole: keep it on the phone, and
delete it with `omamobile-earphones record off`.
