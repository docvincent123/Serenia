#!/usr/bin/env python3
"""Offline tests for DHCP IP selection, no root or network required."""
import importlib.util
import json
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from unittest.mock import patch

path = Path(__file__).resolve().parents[1] / "deploy" / "lemvori-care" / "network-address.py"
spec = importlib.util.spec_from_file_location("lemvori_network_address", path)
network = importlib.util.module_from_spec(spec)
spec.loader.exec_module(network)


def interface(name, ip, state="UP"):
    return {"ifname": name, "operstate": state, "addr_info": [
        {"family": "inet", "scope": "global", "local": ip}]}


def run():
    assert network.select([], [], "") == "127.0.0.1"
    assert network.select([interface("lo", "127.0.0.1")], [], "") == "127.0.0.1"
    interfaces = [interface("docker0", "172.17.0.1"), interface("enp2s0", "192.168.1.20"),
                  interface("wlp1s0", "192.168.50.10")]
    routes = [{"dst": "default", "dev": "wlp1s0"}]
    assert network.select(interfaces, routes, "") == "192.168.50.10"
    assert network.select(interfaces, routes, "192.168.1.20") == "192.168.50.10"
    assert network.select(interfaces, routes, "192.168.50.10") == "192.168.50.10"
    assert network.select([interface("enp2s0", "10.9.1.3")], [], "192.168.50.10") == "10.9.1.3"
    assert network.select([interface("enp2s0", "8.8.8.8")], [], "") == "127.0.0.1"
    assert network.select([interface("enp2s0", "192.168.1.20", "DOWN")], [], "") == "127.0.0.1"
    interfaces.append(interface("tailscale0", "100.65.10.4"))
    interfaces.append(interface("eth2", "203.0.113.20"))
    assert network.assigned_ipv4(interfaces) == {"127.0.0.1", "172.17.0.1", "192.168.1.20", "192.168.50.10", "100.65.10.4", "203.0.113.20"}

    def cli(*args):
        stream = StringIO()
        with patch("sys.argv", [str(path), *args]), redirect_stdout(stream), patch.object(
            network.subprocess, "check_output", side_effect=[json.dumps(interfaces), json.dumps(routes)]
        ):
            network.main()
        return stream.getvalue().strip()

    assert cli("--require-address", "auto") == "auto"
    assert cli("--preferred", "192.168.1.20", "192.168.50.10") == "192.168.1.20"
    assert cli("--require-address", "203.0.113.20") == "203.0.113.20"
    assert cli("--preferred", "100.65.10.4") == "100.65.10.4"
    assert cli("--preferred", "192.168.9.99") == "192.168.50.10"
    for address in ("192.168.9.99", "192.168.1.20:8443", "invalid"):
        try:
            cli("--require-address", address)
        except SystemExit:
            pass
        else:
            raise AssertionError(f"Unassigned or invalid address accepted: {address}")
    print("PASS: automatic, manually selected, and unavailable IPv4 addresses")


if __name__ == "__main__":
    run()
