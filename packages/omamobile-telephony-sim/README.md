# omamobile-telephony-sim

Ring the phone, or send it an SMS, with no modem, no SIM and nobody on the
other end, so the call and message UI can be tested by a script or an
agent: the shell's call card over the lock screen, the ringtone and
vibration, the incoming-call, missed-call and message notifications with
inline reply, and the Phone and Messages apps.

- `omamobile-fake-modem`: a scripted ModemManager 1.24 on a **private**
  bus. It is a Python port of omatel's own test double
  (`omatel_mock::mm`, `omatel-mock-mm`) with the same control interface,
  `org.omatel.MockModem` at `/org/omatel/MockModem` (Ring, RemoteAnswer,
  RemoteHangup, ReceiveSms, Deliver, SetAutoAnswer). It adds `StatusReport`
  (a delivery report as a separate status-report SMS, which is how QMI
  modems such as the OnePlus 7T's send it), `SetFailSends`, `SetLocked` and
  `Record`, plus a small logind stub for omatel-agent's lock probe (locked,
  unlocked, or mirroring the real session). It refuses the machine's real
  system bus.
- `omamobile-telephony-sim`: starts a private bus, the fake modem and a
  second `omatel-agent` bound to it on the user's **real** session bus, so
  the real shell and apps react. The real agent is stopped while it runs
  (real calls aren't answered: use it in a test window) and restarted by
  `stop`. The sim agent keeps its call log and messages in a scratch
  directory, never the user's own.

```
omamobile-telephony-sim start [--locked yes|no|mirror]
omamobile-telephony-sim ring +12025550123     # the call card rings
omamobile-telephony-sim answer                # as a swipe would (Phone1.Answer)
omamobile-telephony-sim remote-hangup         # the caller hangs up
omamobile-telephony-sim sms +12025550142 "Are we still on for 6?"
omamobile-telephony-sim record                # what reached the modem, as JSON
omamobile-telephony-sim stop
```

On a phone, from a computer, with
[omamobile-remote](../omamobile-remote) for the session and screenshots:

```
ssh phone omamobile-remote run omamobile-telephony-sim start --locked mirror
ssh phone omamobile-remote lock
ssh phone omamobile-remote run omamobile-telephony-sim ring
ssh phone omamobile-remote shot /tmp/incoming-locked.png
ssh phone omamobile-remote run omamobile-telephony-sim stop
```

## Tests

`test/all` runs, with no phone and on private buses only:

1. `test/fake-modem.py`: the fake modem against ModemManager's contract as
   omatel reads it (object layout, property types, the call and SMS state
   machines, signals, the control interface, the logind stub).
2. `test/scenes.py`: scenes end to end through the **real** omatel-agent
   (`OMATEL_AGENT=...`, built from omatel with `cargo build --release -p
   omatel-agent`; skipped without one), the shell's `omamobile-call-watch`
   (what the call card draws), and stand-ins for the notification server,
   feedbackd and callaudiod that record what they are asked:
   - an incoming call: card, ring through feedbackd, notification with
     Answer/Decline, answer, call mode, mute and speaker reaching call
     audio, keypad tones reaching the modem, hang up, the sleep inhibitor;
   - a missed call (notification, missed count), a call declined from its
     notification, call waiting, Do Not Disturb (silenced, no ring);
   - an SMS unlocked (sender, text, inline reply that goes out) and locked
     ("New message" only), and delivery reports both ways (the
     status-report one is a TODO on upstream omatel 0.2.4; with the fork's
     patch set `OMATEL_STATUS_REPORT_PATCHED=1`).

`SCENES_OUT=DIR` keeps each scene's call-card states, notifications and
modem record as JSON, the input for golden screenshots.
