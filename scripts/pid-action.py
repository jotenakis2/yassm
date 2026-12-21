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

inspect-group <pid>...
    Inspects every PID and returns them as one JSON object; members that
    already exited are listed in "gone". Used by the App-mode PID cell.

signal-group <TERM|KILL> <pid> <starttime> [<pid> <starttime>...]
    Verifies every member first (start time and current-user ownership),
    then signals all of them through pidfds. A single other-user member
    refuses the whole group before anything is signalled.

The start time is the identity the caller chose from a row it displayed.
"0" is legitimate (PID 1 and kernel threads start at tick 0); an empty or
non-digit one is refused as invalid arguments before opening any process.
inspect and inspect-group take no start time: they read the live one and
print it.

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
    name = name.replace("\t", " ").replace("\r", " ").replace("\n", " ")
    if not name:
        name = f"pid {pid}"
    fields = data[close + 1:].split()

    if len(fields) <= 19:
        raise OSError("malformed stat")

    # Plain ASCII digits only: int() alone would also accept a sign, spaces
    # or underscores, and the printed value must be a string of digits.
    token = fields[19]

    if not token.isascii() or not token.isdigit():
        raise OSError("malformed stat")

    starttime = int(token, 10)

    return name, starttime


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


def inspect_group(pids):
    members = []
    gone = []

    for pid in pids:
        try:
            info = inspect_process(pid)
        except (Gone, OSError):
            gone.append(pid)
            continue

        member = {"pid": pid}
        member.update(info)
        members.append(member)

    uid = members[0]["uid"] if members and all(member["uid"] == members[0]["uid"] for member in members) else -1
    name = members[0]["name"] if members else ""

    return {
        "uid": uid,
        "name": name,
        "members": members,
        "gone": gone,
    }


def send_signal_group(signal_name, pairs):
    if signal_name == "TERM":
        number = signal.SIGTERM
    elif signal_name == "KILL":
        number = signal.SIGKILL
    else:
        raise Usage("invalid signal")

    opened = []
    gone = 0
    failed = 0
    changed = False

    try:
        for pid, expected in pairs:
            try:
                pidfd = os.pidfd_open(pid)
            except (FileNotFoundError, ProcessLookupError):
                gone += 1
                continue
            except OSError:
                failed += 1
                continue

            try:
                try:
                    _, actual = read_stat(pid)
                except Gone:
                    gone += 1
                    continue
                except OSError:
                    failed += 1
                    continue

                if actual != expected:
                    gone += 1
                    changed = True
                    continue

                try:
                    uid = read_uid(pid)
                except Gone:
                    gone += 1
                    continue
                except OSError:
                    failed += 1
                    continue

                if uid != os.geteuid():
                    raise PermissionError("process belongs to another user")
            except BaseException:
                os.close(pidfd)
                raise

            opened.append((pid, pidfd))

        if gone > 0:
            # A member whose identity no longer matches refuses the whole
            # group before anything is signalled.
            raise Gone("process changed" if changed else "process gone")

        if failed > 0:
            # Refuse the group before sending anything when a member cannot
            # be verified; partial verification is not safe enough.
            raise OSError("could not verify every process in the group")

        sent = 0

        for _pid, pidfd in opened:
            try:
                signal.pidfd_send_signal(pidfd, number)
                sent += 1
            except ProcessLookupError:
                gone += 1
            except OSError:
                failed += 1

        if sent == 0 and gone > 0 and failed == 0:
            raise Gone("process gone")

        if gone > 0 or failed > 0:
            raise OSError(f"{sent} signalled, {gone} gone, {failed} failed")
    finally:
        for _pid, pidfd in opened:
            try:
                os.close(pidfd)
            except OSError:
                pass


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

    if len(argv) >= 3 and argv[1] == "inspect-group":
        pids = [parse_pid(raw) for raw in argv[2:]]
        print(json.dumps(inspect_group(pids), ensure_ascii=False))
        return 0

    if len(argv) >= 5 and argv[1] == "signal-group":
        rest = argv[3:]

        if len(rest) < 2 or len(rest) % 2 != 0:
            raise Usage("invalid arguments")

        pairs = []

        for index in range(0, len(rest), 2):
            pairs.append((parse_pid(rest[index]), parse_starttime(rest[index + 1])))

        send_signal_group(argv[2], pairs)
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
