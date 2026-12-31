"""Resolve the same offline library directory used by common.sh."""
import os

HERE = os.path.dirname(os.path.abspath(__file__))


def offline_base():
    base = os.environ.get("OFFLINE_BASE", "")
    if not base and os.path.isfile(os.path.join(HERE, ".ghl-resilience-box")):
        base = os.path.dirname(HERE)
    if not base:
        config = os.path.expanduser("~/.config/ghl-resilience-box/location")
        try:
            with open(config) as f:
                base = f.readline().rstrip("\n")
        except OSError:
            pass
    if not base:
        base = os.path.expanduser("~/Offline")
    return os.path.expanduser(base)
