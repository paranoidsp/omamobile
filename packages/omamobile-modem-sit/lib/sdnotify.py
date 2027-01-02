# SPDX-License-Identifier: MIT
"""What a service tells systemd about itself."""
import os
import socket


def notify(message):
    """sd_notify without libsystemd."""
    target = os.environ.get('NOTIFY_SOCKET')
    if not target:
        return
    if target.startswith('@'):
        target = '\0' + target[1:]
    with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
        sock.connect(target)
        sock.sendall(message.encode())
