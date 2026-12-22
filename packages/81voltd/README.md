<!-- SPDX-License-Identifier: 0BSD -->

# 81voltd: the IMS data service for VoLTE on Qualcomm modems

Upstream [81voltd](https://gitlab.postmarketos.org/modem/81voltd) (Richard
Acayan, GPL-2.0) at commit `4192511` (v1.2.0 plus 8 leak and reconnect fixes).

On Qualcomm phones the SIP/IMS client runs inside the modem. What the modem
needs from the application processor is a server for QRTR service 770 (IMS
data): the modem asks it to open the `ims` PDN, and 81voltd does that through
ModemManager (a second, multiplexed bearer). Without it the modem's IMS stack
never registers and the IMSA service answers every query with
`InvalidOperation`.

Measured on the OnePlus 7T (SM8150, Airtel India, 2026-12-19): with 81voltd
started, the modem sent its Start Connection request (apn `ims`, IPv6,
profile 2) within 3 seconds; ModemManager connected bearer `ims` on
`qmapmux0.1` beside the internet bearer on `qmapmux0.0`, and IMSA reported
registered over WWAN with voice, SMS, UT and video available. No radio cycle
was needed.

`81voltd.service` replaces upstream's unit: upstream orders itself after a
`ModemManager.target` that does not exist and keeps running when
ModemManager restarts, which leaves it talking to a modem object that is
gone. Ours is `BindsTo=` and `WantedBy=` ModemManager, so it starts and stops
with it. Debug logs: `systemctl edit 81voltd` and set
`Environment=G_MESSAGES_DEBUG=all`.

Known upstream issue: stopping 81voltd does not disconnect the `ims` bearer;
put the modem in low-power mode and back online (or restart ModemManager) to
clear it.

Device packages enable it with a `ModemManager.service.wants/81voltd.service`
link (the OnePlus 7T's `omamobile-device-hotdogb`).
