"""Check that open-fprintd asks polkit before enrolling or deleting fingers.

build.sh runs these tests against the patched open-fprintd sources. They use
mocks, so neither a system bus nor the sensor is needed.
"""
from unittest import mock

import dbus
import pytest

from openfprintd import device as devmod

SENDER = ':1.42'
USER_ID = 1000
METHODS = ['EnrollStart', 'DeleteEnrolledFingers', 'DeleteEnrolledFingers2']


class Harness:
    def __init__(self, monkeypatch, uid=USER_ID):
        self.dev = dev = object.__new__(devmod.Device)
        self.authority = mock.Mock()
        self.callback = mock.Mock()
        self.errback = mock.Mock()
        dev.bus = mock.Mock()
        dev.bus.get_unix_user.return_value = uid
        dev.bus.get_object.return_value = self.authority
        dev.target = mock.Mock()
        dev.owner_watcher = mock.Mock()
        dev.claimed_by = 'alice'
        dev.claim_sender = SENDER
        dev.busy = False
        monkeypatch.setattr(devmod.pwd, 'getpwuid', lambda _: mock.Mock(pw_name='alice'))

    def call(self, method):
        # Call the undecorated behaviour with the arguments D-Bus would pass.
        args = {'EnrollStart': ('right-index-finger',), 'DeleteEnrolledFingers': ('alice',)}
        getattr(self.dev, method)(*args.get(method, ()), SENDER, None,
                                  self.callback, self.errback)

    def polkit(self):
        return self.authority.CheckAuthorization.call_args

    def assert_denied(self, error=devmod.PermissionDenied):
        assert self.dev.target.mock_calls == []
        self.callback.assert_not_called()
        assert isinstance(self.errback.call_args.args[0], error)
        assert self.dev.busy is False


@pytest.mark.parametrize('method', METHODS)
def test_nothing_happens_before_polkit_answers(monkeypatch, method):
    h = Harness(monkeypatch)
    h.call(method)

    assert h.polkit().args[0][1]['name'] == SENDER
    assert h.polkit().args[1] == 'net.reactivated.fprint.device.enroll'
    assert h.dev.target.mock_calls == []
    h.callback.assert_not_called()


@pytest.mark.parametrize('method', METHODS)
def test_allowed_after_authorization(monkeypatch, method):
    h = Harness(monkeypatch)
    h.call(method)
    h.polkit().kwargs['reply_handler']((True, False, {}))

    assert len(h.dev.target.mock_calls) == 1
    h.callback.assert_called_once_with()
    h.errback.assert_not_called()


@pytest.mark.parametrize('method', METHODS)
def test_denied_by_polkit(monkeypatch, method):
    h = Harness(monkeypatch)
    h.call(method)
    h.polkit().kwargs['reply_handler']((False, False, {}))
    h.assert_denied()


@pytest.mark.parametrize('method', METHODS)
def test_polkit_error_denies(monkeypatch, method):
    h = Harness(monkeypatch)
    h.call(method)
    h.polkit().kwargs['error_handler'](dbus.DBusException('timed out'))
    h.assert_denied()


@pytest.mark.parametrize('method', METHODS)
def test_missing_polkit_denies(monkeypatch, method):
    h = Harness(monkeypatch)
    h.dev.bus.get_object.side_effect = dbus.DBusException('no such service')
    h.call(method)
    h.assert_denied()


@pytest.mark.parametrize('method', ['EnrollStart', 'DeleteEnrolledFingers2'])
def test_claim_lost_while_waiting_for_the_password(monkeypatch, method):
    h = Harness(monkeypatch)
    h.call(method)
    h.dev.claim_sender = ':1.99'
    h.polkit().kwargs['reply_handler']((True, False, {}))
    h.assert_denied(devmod.ClaimDevice)


@pytest.mark.parametrize('method', METHODS)
def test_root_does_not_need_polkit(monkeypatch, method):
    h = Harness(monkeypatch, uid=0)
    h.call(method)

    h.authority.CheckAuthorization.assert_not_called()
    assert len(h.dev.target.mock_calls) == 1
    h.callback.assert_called_once_with()


def test_failed_enrolment_does_not_leave_the_device_busy(monkeypatch):
    h = Harness(monkeypatch, uid=0)
    h.dev.target.EnrollStart.side_effect = dbus.DBusException('sensor error')
    h.call('EnrollStart')

    assert h.dev.busy is False
    h.errback.assert_called_once()
