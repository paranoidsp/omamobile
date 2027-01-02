# Changelog: OnePlus 7T device support

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows (without the
final `-1`). Versions up to 0.1.0-N counted builds; from here features raise the middle number, fixes the last.

## 0.2.15 (unreleased)

- The log of every call, message and data connection, which our test phones keep, is no longer in this package. What
  was logged stays on the phone.

## 0.2.14 (unreleased)

- The alarm and calls buzz evenly from the start. The slow swell they had stopped and restarted the motor about ten times in
  every buzz, which grated.

## 0.2.13 (unreleased)

- In a call each press of the volume keys changes the voice by about 4 dB, on the earpiece and on the loudspeaker. Before it
  was about 2 dB, and the quietest was hardly quieter than the loudest. The loudest is as loud as before.
- The level you had set keeps its loudness, so its number is higher now.

## 0.2.12 (unreleased)

- With the louder speaker, media is set to 50 % at most, once. Ringtone and alarms stay as you set them.
- The "Pro Audio" sound profile is gone: it went past the speaker's ceiling.

## 0.2.11 (unreleased)

- Ringtone, alarms and media play about 24 dB louder: they came out 48 dB too quietly. Half of that is held back as a
  fixed ceiling no volume setting can pass, because no speaker protection runs on this phone. Calls, earphones and Bluetooth are unchanged.

## 0.2.10 (unreleased)

- The sound driver's helper is loaded early by this package. Before, a file copied to the phone by hand did that.

## 0.2.9 (unreleased)

- The call and SMS log no longer wakes every few seconds. Uses less power.

## 0.2.8 (unreleased)

- The battery temperature guard also runs on the next kernel, which has a guard of its own, until that one is proven on this phone.

## 0.2.7 (unreleased)

- A temperature sensor that hangs is noticed in every state of the charger, except when the battery is full or charging is paused.

## 0.2.6 (unreleased)

- Charging no longer stays slow for hours after the battery was empty. The battery's temperature sensor is now trusted on its own readings; the phone's other gauge, which never sees the temperature, has no say any more.

## 0.2.5 (unreleased)

- The volume keys now change the earpiece volume during a call, up to about 6 dB louder than before. On the loudspeaker
  they can only make a call quieter for now.

## 0.2.4 (2026-12-23)

- A notification that comes while the phone is busy no longer switches vibration off for good (feedbackd's timer fault); it is two short buzzes closer together.

## 0.2.3 (unreleased)

- The phone log no longer counts mobile data that was turned off by hand as a failure.
- A new battery temperature notice takes the place of the last one, so they no longer pile up on the screen.

## 0.2.2 (unreleased)

- After airplane mode the phone checks that VoLTE calls work again, and repairs it if not.

## 0.2.1 (unreleased)

- New version numbering; nothing else changes from 0.1.0-14.
- New: the phone watches the battery's temperature while it charges. From 43 °C it charges slowly, at 45 °C it stops until 42 °C, and it doesn't charge a battery below 0 °C. If the temperature can't be read, it charges slowly (500 mA) and says so. While a cable is in and it charges, the phone doesn't go to sleep; the screen still turns off.

## 0.1.0-14 (2026-12-21)

- Keeps a log of how calls, texts, VoLTE and mobile data went, so a missed call or text can be explained afterwards.
