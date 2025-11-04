# lxd-os-update

Ansible project to run OS updates on LXD VMs and containers. The following is performed:

+ Start stopped and frozen instances (controled with variable)
+ Install OS updates on YUM/APT based distros, and Windows
+ Restore instance previous stop/freeze state

## Limitations

The existing Ansible LXD inventory plugin hardcodes the `ansible_connection` variable to 'ssh' when it finds an IP address assigned to an instance, and `ansible_host` to the IP address. This brakes the use of the LXD connection plugin, even if you overwrite `ansible_connection` as it uses the discovered IP address for `ansible_host`:

```
$ ansible-inventory --host ubuntu-2404
{
    "ansible_connection": "ssh",
    "ansible_host": "10.48.212.128",
    "ansible_lxd_os": "ubuntu",
    "ansible_lxd_profile": [
        "default"
    ],
    "ansible_lxd_project": "default",
    "ansible_lxd_release": "noble",
    "ansible_lxd_state": "running",
    "ansible_lxd_type": "virtual-machine"
}

$ ansible -m ping ubuntu-2404 -e 'ansible_connection=lxd' -vvvv
[...]
redirecting (type: connection) ansible.builtin.lxd to community.general.lxd
<10> ESTABLISH LXD CONNECTION FOR USER: root
<10> EXEC /bin/sh -c 'echo ~root && sleep 0'
<10> EXEC /bin/sh -c 'echo "`pwd`" && sleep 0'
<10> EXEC /bin/sh -c '( umask 77 && mkdir -p "` echo ~/.ansible/tmp `"&& mkdir "` echo ~/.ansible/tmp/ansible-tmp-1761945437.6413083-1473917-248246943489300 `" && echo ansible-tmp-1761945437.6413083-1473917-248246943489300="` echo ~/.ansible/tmp/ansible-tmp-1761945437.6413083-1473917-248246943489300 `" ) && sleep 0'
[ERROR]: Task failed: Failed to create temporary directory. In some cases, you may have been able to authenticate and did not have permissions on the target directory. Consider changing the remote tmp path in ansible.cfg to a path rooted in "/tmp", for more error information use -vvv. Failed command was: _ShellCommand(command='( umask 77 && mkdir -p "` echo ~/.ansible/tmp `"&& mkdir "` echo ~/.ansible/tmp/ansible-tmp-1761945437.6413083-1473917-248246943489300 `" && echo ansible-tmp-1761945437.6413083-1473917-248246943489300="` echo ~/.ansible/tmp/ansible-tmp-1761945437.6413083-1473917-248246943489300 `" )', input_data=None), exited with result 1, stderr output: Error: Failed to fetch instance "10" in project "default": Instance not found
Origin: <adhoc 'ping' task>

{'action': 'ping', 'args': {}, 'timeout': 0, 'async_val': 0, 'poll': 15}

ubuntu-2404 | UNREACHABLE! => {
    "changed": false,
    "msg": "Task failed: Failed to create temporary directory. In some cases, you may have been able to authenticate and did not have permissions on the target directory. Consider changing the remote tmp path in ansible.cfg to a path rooted in \"/tmp\", for more error information use -vvv. Failed command was: _ShellCommand(command='( umask 77 && mkdir -p \"` echo ~/.ansible/tmp `\"&& mkdir \"` echo ~/.ansible/tmp/ansible-tmp-1761945437.6413083-1473917-248246943489300 `\" && echo ansible-tmp-1761945437.6413083-1473917-248246943489300=\"` echo ~/.ansible/tmp/ansible-tmp-1761945437.6413083-1473917-248246943489300 `\" )', input_data=None), exited with result 1, stderr output: Error: Failed to fetch instance \"10\" in project \"default\": Instance not found",
    "unreachable": true
}
```

> Error: `Error: Failed to fetch instance "10"`

The solution was to use a custom inventory script, included in the project. Windows instances have the `ansible_connection` set to 'ssh' in group_vars.

## Requirements

The following is needed:

+ Ansible (host)
  + Ansible collections (see `requirements.yml`):
    + community.general
    + ansible.windows
+ The `image.os` config attribute needs to be set to the OS of instance (instructions below)
+ `python3` should be installed on guest instances (accordingly to your Ansible version)
+ The LXD agent needs to be installed and runningon the guest instances for the Ansible LXD connection plugin to work
+ For Windows servers we will use SSH, so OpenSSH server needs to be configured, and the user needs to be an administrator (instructions below)

### The `image.os` Config Attribute

The `config:image.os` value needs to be set for each instance:

```
$ lxc list -cns,image.os:OS
+------------------+---------+--------+
|       NAME       |  STATE  |   OS   |
+------------------+---------+--------+
| jellyfin         | RUNNING | ubuntu |
+------------------+---------+--------+
| rhel9            | STOPPED | rhel   |
+------------------+---------+--------+
| ubuntu-2404      | STOPPED | ubuntu |
+------------------+---------+--------+
| unifi-controller | STOPPED | ubuntu |
+------------------+---------+--------+
| windows11        | RUNNING |        |    <-- MISSING
+------------------+---------+--------+
```

You can set it with `lxc config set [instance] image.os=[os-type]`:

```
# Example for a Windows 11 instance
$ lxc config set windows11 image.os=windows

# Example for a RHEL 9 instance
$ lxc config set rhel9 image.os=rhel
```

### LXD Agent

The agent must be installed and running on the instances. Follow the instructions for your distro(s).

### SSH Server on Windows

SSH needs to be configured, preferrably with an SSH key.

a. Enable OpenSSH server and configure the firewall:

```PowerShell
# Start the sshd service
Start-Service sshd

# OPTIONAL but recommended:
Set-Service -Name sshd -StartupType 'Automatic'

# Install the OpenSSH Server
Add-WindowsCapability -Online -Name (Get-WindowsCapability -Online | Where-Object Name -like 'OpenSSH.Server*').name

# Confirm the Firewall rule is configured. It should be created automatically by setup. Run the following to verify
if (!(Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue)) {
    Write-Output "Firewall Rule 'OpenSSH-Server-In-TCP' does not exist, creating it..."
    New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22
} else {
    Write-Output "Firewall rule 'OpenSSH-Server-In-TCP' has been created and exists."
}
```

b. Test the connection

c. Create a new ssh key pair if desired

d. Copy the contents of your public key (e.g.: `id_rsa.pub`) to `C:\ProgramData\ssh\administrators_authorized_keys`

e. Change de default shell to PowerShell in the registry key `HKEY_LOCAL_MACHINE\SOFTWARE\OpenSSH\DefaultShell`:

```PowerShell
New-ItemProperty -Path "HKLM:\SOFTWARE\OpenSSH" -Name DefaultShell -Value "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -PropertyType String -Force
```

f. Install the PSWindowsUpdate PowerShell Module for updates

```PowerShell
# Install module
Install-Module -Name PSWindowsUpdate

# Enable execution
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned
```

![](.attachments/PSWindowsUpdate_Install.png)

g. Update the `ansible_user` and `ansible_ssh_private_key_file` variables in `./inventory/group_vars/windows.yml`:

```yaml
ansible_user:
ansible_ssh_private_key_file:
```

h. Test the connection in ansible

```
$ ansible windows11 -m raw -a 'get-date'
windows11 | CHANGED | rc=0 >>

Tuesday, October 28, 2025 7:48:35 PM
```

## Variables

You can control different behaviors using the defaults and vars role variables.

### Role defaults

Enable the reboot of instances, if needed, after the update:

```
reboot_if_needed: true
```

Enable/disable updates on non running instances:

```
update_non_running: true
```

#### Role vars

Specifies what distros are interpreted as apt/yum. You can add distros as needed.

```
apt_distros:
  - debian
  - kali
  - raspbian
  - ubuntu

yum_distros:
  - rhel
  - oracle
```

## Running the Playbook

```bash
ansible-playbook playbooks/os-update.yml
```
