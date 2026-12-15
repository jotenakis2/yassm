#!/usr/bin/python3
"""Inspect a process or signal it without racing PID reuse.

inspect <pid>
    Reads the process identity (UID, name, command line, start time) and
    prints it as JSON. The start time from /proc/<pid>/stat is the identity
    token used by the signal command.

signal <pid> <starttime> <TERM|KILL>
    Opens a pidfd for <pid>, verifies that /proc/<pid>/stat still has the
    recorded start time, then signals through the pidfd. A process that
    exited and had its PID reused is therefore never signalled by mistake.

Exit status: 0 success, 2 process gone or reused, 3 invalid arguments,
1 other failure.
"""

import json
import os
import signal
import sys

EXIT_FAILED = 1
EXIT_GONE = 2
EXIT_USAGE = 3


class Gone(Exception):
    pass


class Usage(Exception):
    pass


def parse_pid(raw):
    if not raw or len(raw) > 10 or any(ch < "0" or ch > "9" for ch in raw):
        raise Usage("invalid pid")

    pid = int(raw, 10)

    if pid <= 0 or pid > 2**31 - 1:
        raise Usage("invalid pid")

    return pid


def parse_starttime(raw):
    if not raw or len(raw) > 20 or any(ch < "0" or ch > "9" for ch in raw):
        raise Usage("invalid start time")

    return int(raw, 10)


def read_stat(pid):
    try:
        with open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace") as handle:
            data = handle.read()
    except (FileNotFoundError, ProcessLookupError):
        raise Gone("process gone") from None

    close = data.rfind(")")
    opening = data.find("(")

    if opening < 0 or close <= opening:
        raise OSError("malformed stat")

    name = data[opening + 1:close]
    fields = data[close + 1:].split()

    if len(fields) <= 19:
        raise OSError("malformed stat")

    return name, int(fields[19], 10)


def read_uid(pid):
    try:
        with open(f"/proc/{pid}/status", "r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                if line.startswith("Uid:"):
                    fields = line.split()

                    if len(fields) >= 2:
                        return int(fields[1], 10)
    except (FileNotFoundError, ProcessLookupError):
        raise Gone("process gone") from None

    raise OSError("process owner unavailable")


def read_command(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as handle:
            raw = handle.read(65536)
    except (FileNotFoundError, ProcessLookupError):
        raise Gone("process gone") from None

    text = raw.replace(b"\0", b" ").decode("utf-8", "replace")

    return " ".join(text.split())


def inspect_process(pid):
    name, before = read_stat(pid)

    try:
        pidfd = os.pidfd_open(pid)
    except (FileNotFoundError, ProcessLookupError):
        raise Gone("process gone") from None

    try:
        _, middle = read_stat(pid)

        if middle != before:
            raise Gone("process changed")

        uid = read_uid(pid)
        command = read_command(pid)
        _, after = read_stat(pid)

        if after != before:
            raise Gone("process changed")

        if not command:
            command = name

        return {
            "uid": uid,
            "name": name,
            "command": command,
            "starttime": str(before),
        }
    finally:
        os.close(pidfd)


def send_signal(pid, expected, signal_name):
    if signal_name == "TERM":
        number = signal.SIGTERM
    elif signal_name == "KILL":
        number = signal.SIGKILL
    else:
        raise Usage("invalid signal")

    try:
        pidfd = os.pidfd_open(pid)
    except (FileNotFoundError, ProcessLookupError):
        raise Gone("process gone") from None

    try:
        try:
            _, actual = read_stat(pid)
        except Gone:
            raise Gone("process gone") from None

        if actual != expected:
            raise Gone("process changed")

        if read_uid(pid) != os.geteuid():
            raise PermissionError("process belongs to another user")

        try:
            signal.pidfd_send_signal(pidfd, number)
        except ProcessLookupError:
            raise Gone("process gone") from None
    finally:
        os.close(pidfd)


def main(argv):
    if len(argv) == 3 and argv[1] == "inspect":
        pid = parse_pid(argv[2])
        print(json.dumps(inspect_process(pid), ensure_ascii=False))
        return 0

    if len(argv) == 5 and argv[1] == "signal":
        pid = parse_pid(argv[2])
        expected = parse_starttime(argv[3])
        send_signal(pid, expected, argv[4])
        return 0

    raise Usage("invalid arguments")


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except Usage as error:
        print(str(error), file=sys.stderr)
        sys.exit(EXIT_USAGE)
    except Gone as error:
        print(str(error), file=sys.stderr)
        sys.exit(EXIT_GONE)
    except OSError as error:
        print(error.strerror or str(error), file=sys.stderr)
        sys.exit(EXIT_FAILED)
