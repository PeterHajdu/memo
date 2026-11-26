# Fixed OpenBSD VM network for fobsd

Configure these files on the **OpenBSD host running vmd**, not inside the guest
or in fobsd's target-machine templates. This example gives the host a permanent
provisioning address, `10.77.0.1`, and guests DHCP addresses on `10.77.0.0/24`.
Choose a different subnet if this one overlaps your LAN, VPN, or another route.
The examples assume `vport0` and `veb0` are available.

## Why a DHCP service is needed here

`vmctl -L` and `local interface` already provide DHCP through vmd. They generate
per-interface networks automatically; you do not need dhcpd for that mode.
The global `local prefix` changes the allocation pool rather than assigning a
single fixed host gateway to every VM. See [vm.conf(5)](https://man.openbsd.org/vm.conf).

This guide uses a shared virtual switch instead. **Yes, you must enable and
start a separate DHCP server for this setup.** Do not use `local interface` or
`-L` for the guest interface connected to this switch.

If you only need a stable HTTP_BASE and already have a reachable, stable host
LAN address, you can keep vmd's automatic networking and use that LAN address
instead. The remainder of this guide is for fixing the VM network itself.

## 1. Give the host a persistent address

Create `/etc/hostname.vport0`:

```text
inet 10.77.0.1 255.255.255.0
up
```

Create `/etc/hostname.veb0`:

```text
add vport0
up
```

Activate them in this order:

```sh
doas sh /etc/netstart vport0
doas sh /etc/netstart veb0
```

The hostname files recreate the interfaces at boot. Keep the physical uplink
out of this bridge: this is a routed private network. `vport0` connects the
host's IP stack to the bridge; guest tap interfaces will be attached by vmd.
See [veb(4)](https://man.openbsd.org/veb.4) and the
[virtualization networking guide](https://www.openbsd.org/faq/faq16.html#Networking).

## 2. Enable IPv4 forwarding

Add or update this line in `/etc/sysctl.conf`:

```text
net.inet.ip.forwarding=1
```

Apply it now:

```sh
doas sysctl net.inet.ip.forwarding=1
```

This lets the host route guest traffic to its uplink. The persistent setting
keeps forwarding enabled after reboot. See the
[OpenBSD networking examples](https://www.openbsd.org/faq/faq16.html#Networking).

## 3. Merge routing and NAT rules into the host's PF configuration

Edit the host's `/etc/pf.conf`, preserving its existing management-access rules.
Do not use the guest's `templates/pf.conf` as the host firewall configuration.

Put these macros with the other macros near the top:

```pf
vm_if = "vport0"
vm_net = "10.77.0.0/24"
vm_host = "10.77.0.1"
```

Merge these rules into the filtering section:

```pf
# Translate guest traffic using the host's default-route interface address.
match out on egress inet from $vm_net to any nat-to (egress)

# DHCP discovery can originate from 0.0.0.0 before a lease exists.
pass in quick on $vm_if inet proto udp from any port 68 \
    to { 255.255.255.255, $vm_host } port 67
pass out quick on $vm_if inet proto udp from $vm_host port 67 \
    to any port 68

# Guests may fetch provisioning files and ping their host gateway.
pass in quick on $vm_if inet proto tcp from $vm_net to $vm_host port 80
pass in quick on $vm_if inet proto icmp from $vm_net to $vm_host icmp-type echoreq

# Keep other host services private, then permit guest routing.
block in quick on $vm_if inet from any to self
pass in quick on $vm_if inet from $vm_net to any
pass out on egress inet from $vm_net to any
```

These are additions, not a complete replacement ruleset. Place them before
conflicting `quick` rules and account for later outbound rules. An existing
`pass out` may already cover the final rule. Do not skip PF on `vport0`.
NAT changes source addresses; forwarding and pass rules permit routed traffic.
Replies use PF state. This permits guest access to reachable LAN destinations
as well as the internet; it is not an isolation policy. See
[pf.conf(5)](https://man.openbsd.org/pf.conf).

Check syntax before loading:

```sh
doas pfctl -nf /etc/pf.conf
doas pfctl -f /etc/pf.conf
doas pfctl -s info
```

If PF is disabled, enable it with `doas pfctl -e`. Review firewall changes from
an available host console if you administer the machine remotely.

## 4. Configure and start DHCP

Merge this subnet into `/etc/dhcpd.conf`:

```text
subnet 10.77.0.0 netmask 255.255.255.0 {
    option routers 10.77.0.1;
    option domain-name-servers 1.1.1.1;
    range 10.77.0.100 10.77.0.200;
}
```

Use your network's reachable DNS resolver if public DNS is unavailable. The
host need not run a DNS server: guests contact the advertised resolver through
NAT. See [dhcpd.conf(5)](https://man.openbsd.org/dhcpd.conf).

Validate the configuration and enable the service:

```sh
doas dhcpd -n -c /etc/dhcpd.conf
doas rcctl enable dhcpd
doas rcctl set dhcpd flags vport0
doas rcctl start dhcpd
```

If dhcpd is already running, use `doas rcctl restart dhcpd` after updating its
configuration or flags. If it already serves other interfaces, include those
in the flags as well rather than replacing them with only `vport0`. Restrict it
to the intended interfaces. Confirm it is running with `doas rcctl check dhcpd`.
See [dhcpd(8)](https://man.openbsd.org/dhcpd) and
[rcctl(8)](https://man.openbsd.org/rcctl).

## 5. Attach the VM to the switch

Add this switch to `/etc/vm.conf`:

```text
switch "provisioning" {
    interface veb0
}
```

Inside your existing VM block, replace `local interface` with:

```text
interface { switch "provisioning" }
```

Keep the VM's disk, memory, and boot-media configuration. For an existing VM,
shut it down cleanly before changing its interface. Validate and load the
configuration, then start the VM again:

```sh
doas vmd -n -f /etc/vm.conf
doas rcctl enable vmd
# If vmd is stopped:
doas rcctl start vmd
# If vmd is already running, use this instead:
# doas vmctl reload
doas vmctl start sandbox
```

Use the VM's actual name. If its configuration auto-started it already, there
is no need for the final start command. The guest should use DHCP on `vio0`,
as fobsd's generated installer response already specifies. The host stays at
`10.77.0.1` even if guest leases change. See
[vm.conf(5)](https://man.openbsd.org/vm.conf) and
[vmctl(8)](https://man.openbsd.org/vmctl).

## 6. Serve the installation files at the fixed address

Set this in your project's `fobsd.conf` before building:

```ini
HTTP_BASE=http://10.77.0.1/fastobsd
```

Build with `fobsd build`. For `HOSTNAME=sandbox`, publish the generated inner
`sandbox/` directory as `/var/www/htdocs/fastobsd/sandbox`, following the ownership
and permissions commands in [the README](../README.md#serve-and-install).

Merge this server into the host's `/etc/httpd.conf`:

```text
server "provisioning" {
    listen on 10.77.0.1 port 80
    root "/htdocs/fastobsd"
    location "/fastobsd/*" {
        request strip 1
    }
}
```

Validate and start it:

```sh
doas httpd -n
doas rcctl enable httpd
doas rcctl start httpd
```

If already running, use `doas rcctl reload httpd` after validation instead.
The host's provisioning service is separate from the guest's `ENABLE_HTTPS`
setting. Installation files contain a password hash: serve them only on the
trusted provisioning network and remove them after installation.

Boot the guest installer and give it this response-file URL:

```text
http://10.77.0.1/fastobsd/sandbox/install.conf
```

## 7. Verify the path before installing

On the host:

```sh
ifconfig vport0
ifconfig veb0
sysctl net.inet.ip.forwarding
doas rcctl check dhcpd httpd vmd
doas pfctl -sr
doas pfctl -sn
```

From the guest, after DHCP configuration (or from the installer's shell):

```sh
ifconfig vio0
route -n show -inet
ping -c 3 10.77.0.1
ftp -o /tmp/install.conf http://10.77.0.1/fastobsd/sandbox/install.conf
ftp -o /tmp/index.txt http://10.77.0.1/fastobsd/sandbox/8.0/amd64/index.txt
ftp -o /tmp/openbsd.html https://www.openbsd.org/
```

Expect a guest address in `10.77.0.100–10.77.0.200` and default gateway
`10.77.0.1`. If DHCP fails, inspect `doas tcpdump -ni vport0 'port 67 or port 68'`
on the host. If HTTP works but external HTTPS fails, check DNS, forwarding,
NAT, and the host's outbound firewall rules. Package installation during first
boot needs that external connectivity.

This guide describes host configuration to apply manually; fobsd does not
configure the host's network or start these services itself.
