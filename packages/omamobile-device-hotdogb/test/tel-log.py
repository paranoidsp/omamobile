#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline tests for libexec/tel-log: ModemManager signal sequences in, outcome records out (no D-Bus, no phone)."""
import importlib.machinery, importlib.util, json, os, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader('tel_log', os.path.join(HERE, '..', 'libexec', 'tel-log'))
spec = importlib.util.spec_from_loader('tel_log', loader)
T = importlib.util.module_from_spec(spec)
loader.exec_module(T)
CALL = '/org/freedesktop/ModemManager1/Call/%d'
SMS = '/org/freedesktop/ModemManager1/SMS/%d'
MODEM = '/org/freedesktop/ModemManager1/Modem/0'


class FakeSys:
    def __init__(self):
        self.props = {}
        self.ims_ok = {'voice': True, 'sms': True}
        self.sim = True
        self.in_call = True
        self.routes = {'wlan0', 'rmnet_data0'}
        self.data = (24.5, 'mobile data up')
        self.off = False

    def prop(self, path, iface, name):
        return self.props.get((path, name))

    def ims(self, what):
        return self.ims_ok[what]

    def has_sim(self):
        return self.sim

    def audio_in_call(self):
        return self.in_call

    def default_routes(self):
        return set(self.routes)

    def data_turned_off(self):
        return self.off

    def data_up_s(self):
        return self.data


def sig(path, iface, member, *data):
    return {'type': 'signal', 'path': path, 'interface': T.MM + '.' + iface, 'member': member,
            'payload': {'type': '', 'data': list(data)}}


class Base(unittest.TestCase):
    def setUp(self):
        self.t = 0.0
        self.recs = []
        self.s = FakeSys()
        self.uptime = 50.0
        self.lg = T.Logger(self.s, writer=lambda r: self.recs.append(r) or r, clock=lambda: self.t, up=lambda: self.uptime)

    def call(self, n, direction, states, reason_end, gap=1.0):
        self.s.props[(CALL % n, 'Direction')] = {'in': 1, 'out': 2}[direction]
        self.lg.signal(sig(MODEM, 'Modem.Voice', 'CallAdded', CALL % n))
        prev = 0
        for st in states:
            self.lg.signal(sig(CALL % n, 'Call', 'StateChanged', prev, st, 1 if direction == 'out' else 2))
            prev = st
            self.t += gap
        self.lg.signal(sig(CALL % n, 'Call', 'StateChanged', prev, T.TERMINATED, reason_end))
        return self.recs[-1]


class Calls(Base):
    def test_outgoing_ok_with_duration(self):
        r = self.call(1, 'out', [T.DIALING, T.RINGING_OUT, T.ACTIVE], 4, gap=30)
        self.assertEqual((r['kind'], r['dir'], r['result'], r['stage'], r['duration_s']), ('call', 'out', 'ok', 'active', 30))
        self.assertNotIn('number', json.dumps(r))

    def test_outgoing_error_at_dial_without_ims_is_ims_stage(self):
        self.s.ims_ok['voice'] = False
        r = self.call(2, 'out', [T.DIALING], 6)
        self.assertEqual((r['result'], r['stage']), ('fail', 'ims'))
        self.assertIn('IMS voice not registered', r['reason'])

    def test_outgoing_refused_while_ringing_is_unanswered(self):
        r = self.call(3, 'out', [T.DIALING, T.RINGING_OUT], 5)
        self.assertEqual((r['result'], r['stage']), ('unanswered', 'ring'))

    def test_outgoing_removed_before_dialing(self):
        self.s.props[(CALL % 4, 'Direction')] = 2
        self.lg.signal(sig(MODEM, 'Modem.Voice', 'CallAdded', CALL % 4))
        self.lg.signal(sig(MODEM, 'Modem.Voice', 'CallDeleted', CALL % 4))
        r = self.recs[-1]
        self.assertEqual((r['result'], r['stage']), ('fail', 'dial'))

    def test_incoming_unanswered_is_missed_not_failure(self):
        r = self.call(5, 'in', [T.RINGING_IN], 4)
        self.assertEqual((r['dir'], r['result']), ('in', 'missed'))

    def test_active_call_ending_in_error_is_dropped(self):
        r = self.call(6, 'in', [T.RINGING_IN, T.ACTIVE], 6, gap=10)
        self.assertEqual((r['result'], r['stage']), ('dropped', 'active'))

    def test_audio_not_open_after_active(self):
        self.s.in_call = False
        self.s.props[(CALL % 7, 'Direction')] = 2
        self.lg.signal(sig(MODEM, 'Modem.Voice', 'CallAdded', CALL % 7))
        self.lg.signal(sig(CALL % 7, 'Call', 'StateChanged', 0, T.ACTIVE, 3))
        self.t += 9
        self.lg.tick()
        self.assertEqual((self.recs[-1]['stage'], self.recs[-1]['result']), ('audio', 'fail'))
        self.lg.signal(sig(CALL % 7, 'Call', 'StateChanged', T.ACTIVE, T.TERMINATED, 4))
        self.assertEqual((self.recs[-1]['stage'], self.recs[-1]['result']), ('audio', 'fail'))

    def test_audio_open_is_quiet(self):
        self.s.props[(CALL % 8, 'Direction')] = 2
        self.lg.signal(sig(CALL % 8, 'Call', 'StateChanged', 0, T.ACTIVE, 3))
        self.t += 9
        self.lg.tick()
        self.assertFalse([r for r in self.recs if r.get('stage') == 'audio'])


class Sms(Base):
    def test_sent(self):
        self.s.props[(SMS % 1, 'State')] = 1
        self.lg.signal(sig(MODEM, 'Modem.Messaging', 'Added', SMS % 1, False))
        self.t += 3
        self.lg.signal({'type': 'signal', 'path': SMS % 1, 'interface': 'org.freedesktop.DBus.Properties',
                        'member': 'PropertiesChanged',
                        'payload': {'data': [T.SMS_IF, {'State': {'type': 'u', 'data': 5}}, []]}})
        r = self.recs[-1]
        self.assertEqual((r['dir'], r['stage'], r['result'], r['send_s']), ('out', 'send', 'ok', 3.0))

    def test_not_sent_in_time(self):
        self.s.props[(SMS % 2, 'State')] = 4
        self.lg.signal(sig(MODEM, 'Modem.Messaging', 'Added', SMS % 2, False))
        self.t += T.SMS_SEND_TIMEOUT + 1
        self.lg.tick()
        self.assertEqual((self.recs[-1]['stage'], self.recs[-1]['result']), ('send', 'fail'))

    def test_deleted_before_sent(self):
        self.lg.signal(sig(MODEM, 'Modem.Messaging', 'Added', SMS % 3, False))
        self.lg.signal(sig(MODEM, 'Modem.Messaging', 'Deleted', SMS % 3))
        self.assertEqual(self.recs[-1]['result'], 'fail')

    def test_received_and_status_reports(self):
        self.s.props[(SMS % 4, 'PduType')] = 1
        self.lg.signal(sig(MODEM, 'Modem.Messaging', 'Added', SMS % 4, True))
        self.assertEqual((self.recs[-1]['dir'], self.recs[-1]['result']), ('in', 'ok'))
        self.s.props[(SMS % 5, 'PduType')] = T.PDU_STATUS_REPORT
        self.s.props[(SMS % 5, 'DeliveryState')] = 0
        self.lg.signal(sig(MODEM, 'Modem.Messaging', 'Added', SMS % 5, True))
        self.assertEqual((self.recs[-1]['stage'], self.recs[-1]['result']), ('deliver', 'ok'))
        self.s.props[(SMS % 6, 'PduType')] = T.PDU_STATUS_REPORT
        self.s.props[(SMS % 6, 'DeliveryState')] = 0x41
        self.lg.signal(sig(MODEM, 'Modem.Messaging', 'Added', SMS % 6, True))
        self.assertEqual(self.recs[-1]['result'], 'fail')


class Routes(Base):
    def test_wifi_to_lte_handover_gap(self):
        self.lg.route_change()                      # baseline wifi+cell
        self.s.routes = set()
        self.lg.route_change()
        self.t += 4
        self.s.routes = {'rmnet_data0'}
        self.lg.route_change()
        r = self.recs[-1]
        self.assertEqual((r['result'], r['gap_s']), ('ok', 4.0))

    def test_cell_drop_logged(self):
        self.lg.route_change()
        self.s.routes = {'wlan0'}
        self.lg.route_change()
        self.assertEqual((self.recs[-1]['result'], self.recs[-1]['reason']), ('fail', 'mobile data dropped (no cell default route)'))

    def test_data_turned_off_is_not_a_failure(self):    # 7T trip, 2026-12-22: 6 false failures
        self.lg.route_change()
        self.s.routes, self.s.off = {'wlan0'}, True
        self.lg.route_change()
        self.assertEqual((self.recs[-1]['result'], self.recs[-1]['reason']), ('info', 'mobile data turned off'))
        self.s.routes = set()
        self.lg.route_change()
        self.t += 334
        self.s.routes = {'wlan0'}
        self.lg.route_change()
        self.assertEqual((self.recs[-1]['result'], self.recs[-1]['gap_s']), ('info', 334))

    def test_long_gap_with_data_on_is_a_failure(self):
        self.lg.route_change()
        self.s.routes = set()
        self.lg.route_change()
        self.t += 60
        self.s.routes = {'wlan0'}
        self.lg.route_change()
        self.assertEqual(self.recs[-1]['result'], 'fail')

    def test_data_turned_off_reads_nmcli(self):
        out = 'GENERAL.TYPE:wifi\nGENERAL.REASON:0 (No reason given)\n\nGENERAL.TYPE:gsm\nGENERAL.REASON:%s\n'
        s = T.Sys()
        s.run = lambda argv, timeout=15: (0, out % '39 (Device disconnected by user or client)')
        self.assertTrue(s.data_turned_off())
        s.run = lambda argv, timeout=15: (0, out % '0 (No reason given)')
        self.assertFalse(s.data_turned_off())


class Timers(Base):
    def test_boot_data_and_ims(self):
        self.uptime, self.t = 300.0, 300.0
        self.lg.tick()
        kinds = {(r['kind'], r['stage']): r for r in self.recs}
        self.assertEqual(kinds[('data', 'boot')]['result'], 'ok')
        self.assertEqual(kinds[('ims', 'register')]['result'], 'ok')
        self.s.ims_ok['voice'] = False
        self.t += T.IMS_EVERY + 1
        self.uptime = 1300.0
        self.lg.tick()
        self.assertEqual((self.recs[-1]['kind'], self.recs[-1]['result']), ('ims', 'fail'))

    def test_slow_boot_data_fails(self):
        self.s.data = (95.0, 'mobile data up')
        self.uptime = 300.0
        self.lg.tick()
        self.assertEqual([r['result'] for r in self.recs if r['stage'] == 'boot'], ['fail'])


class Due(Base):
    def test_idle_waits_for_the_ims_check_not_five_seconds(self):
        self.uptime = 1000
        self.lg.tick()
        self.assertEqual(self.lg.next_due(), T.IMS_EVERY)

    def test_something_pending_is_looked_at_in_time(self):
        self.uptime = 1000
        self.lg.tick()
        self.lg.sms['/s'] = {'t0': self.t, 'state': 0}
        self.assertLessEqual(self.lg.next_due(), T.SMS_SEND_TIMEOUT + 1)
        self.lg.calls['/c'] = {'audio_due': self.t + 8}
        self.assertEqual(self.lg.next_due(), 8)


class File(unittest.TestCase):
    def test_write_summary_failures(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'x', 'events.jsonl')
            T.write({'kind': 'call', 'dir': 'out', 'result': 'ok', 'stage': 'active', 'reason': 'terminated'}, p)
            T.write({'kind': 'sms', 'dir': 'out', 'result': 'fail', 'stage': 'send', 'reason': 'x'}, p)
            s = T.summary(p)
            self.assertEqual(s['24h'], {'call.ok': 1, 'sms.fail': 1})
            self.assertEqual(len(s['last_failures']), 1)


if __name__ == '__main__':
    unittest.main()
