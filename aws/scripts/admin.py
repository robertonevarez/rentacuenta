#!/usr/bin/env python3
"""Invite-only sign-in and the payment allow-list, through the worker Lambda.

  admin.py add PHONE LABEL     set a phone's sign-in code (asked hidden)
  admin.py remove PHONE        remove the code and sign the phone out
  admin.py list
  admin.py allow PHONE LABEL   may receive real Pey requests
  admin.py disallow PHONE
  admin.py allowed

Uses the AWS CLI with profile `rentacuenta` (AWS_BIN, AWS_PROFILE and STAGE override).
"""
import getpass
import json
import os
import subprocess
import sys
import tempfile

COMMANDS = {
    "add": ("loginCodes:set", ("phone", "label")),
    "remove": ("loginCodes:remove", ("phone",)),
    "list": ("loginCodes:list", ()),
    "allow": ("allowList:add", ("phone", "label")),
    "disallow": ("allowList:remove", ("phone",)),
    "allowed": ("allowList:list", ()),
}


def build_event(argv, ask=getpass.getpass):
    if not argv or argv[0] not in COMMANDS or len(argv) - 1 != len(COMMANDS[argv[0]][1]):
        raise SystemExit(__doc__)
    name, params = COMMANDS[argv[0]]
    args = dict(zip(params, argv[1:]))
    if argv[0] == "add":
        # Never an argument: it would stay in the shell history.
        args["code"] = ask("6-digit code: ")
        if ask("Repeat it: ") != args["code"]:
            raise SystemExit("The codes don't match; nothing changed.")
    return {"admin": name, "args": args}


def invoke(event):
    aws = os.environ.get("AWS_BIN") or os.path.expanduser("~/.local/bin/aws")
    stage = os.environ.get("STAGE", "prod")
    with tempfile.NamedTemporaryFile() as out:
        done = subprocess.run(
            [aws, "lambda", "invoke", "--profile", os.environ.get("AWS_PROFILE", "rentacuenta"),
             "--region", "us-east-2", "--function-name", f"rentacuenta-{stage}-worker",
             "--cli-binary-format", "raw-in-base64-out", "--payload", "file:///dev/stdin", out.name],
            input=json.dumps(event), text=True, capture_output=True,
        )
        if done.returncode:
            raise SystemExit(done.stderr.strip())
        meta = json.loads(done.stdout or "{}")
        with open(out.name) as f:
            body = json.loads(f.read() or "{}")
    if meta.get("FunctionError") or not body.get("ok"):
        raise SystemExit(f"Failed: {body.get('error') or meta.get('FunctionError')}")
    return body.get("result")


if __name__ == "__main__":
    result = invoke(build_event(sys.argv[1:]))
    print("Done." if result is None else json.dumps(result, indent=2, ensure_ascii=False))
