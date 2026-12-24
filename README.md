# Microsoft Defender for Endpoint on NixOS

An unofficial, experimental Nix package and NixOS module for Microsoft Defender for Endpoint (MDE), primarily focused on Endpoint Detection and Response (EDR).

> **Warning:** NixOS is not an officially supported Microsoft Defender for Endpoint distribution. This integration is experimental and should be validated in an isolated environment before production deployment.

## Features

- Native Nix packaging without an FHS container.
- Declarative NixOS integration.
- Support for both traditional and flake-based NixOS configurations.
- Read-only bind mount for vendor binaries.
- Persistent configuration, onboarding and runtime state.
- Service-local FHS compatibility paths.
- eBPF-based EDR telemetry.
- Automated upstream release monitoring.
- Cryptographically verified upstream repository metadata.
- No distribution identity spoofing.

## Compatibility

Tested environment:

| Component | Version |
|---|---|
| NixOS | 26.11 |
| Architecture | x86_64-linux |
| Linux kernel | 6.18.67 |
| Microsoft Defender | 101.26102.0001 |

Other NixOS releases, kernel versions and architectures have not been validated.

## Feature status

| Feature | Status |
|---|---|
| Device onboarding | Working |
| Licensing | Working |
| Microsoft Defender portal integration | Working |
| EDR process telemetry | Working |
| EDR network telemetry | Working |
| EDR file telemetry | Working |
| eBPF sensor | Working |
| Passive mode | Working |
| Security intelligence updates | Working |
| On-demand antivirus scanning | Working |
| Threat quarantine | Working |
| NixOS configuration rebuild | Tested |
| Automatic startup after reboot | Tested |
| Device identity persistence | Tested |
| Real-time antivirus protection | Known limitation |
| Network Protection | Not tested |
| Device Isolation | Not tested |
| Tamper Protection | Not tested |
| Cross-version rollback | Not tested |

These results reflect testing in a specific virtual machine environment and do not guarantee compatibility with other configurations.

## Requirements

- NixOS on x86_64-linux.
- A compatible Linux kernel with eBPF and fanotify support.
- BTF support for the tested eBPF integration.
- Internet connectivity to Microsoft Defender service endpoints.
- A valid Microsoft Defender for Endpoint license.
- Access to your organization's Microsoft Defender portal for device onboarding.

## Installation

### Option 1: Standard NixOS configuration (without flakes)

For traditional, channel-based NixOS installations, add the following to `/etc/nixos/configuration.nix`.

No flake support or additional Nix experimental features are required.

```nix
{ config, lib, pkgs, ... }:

let
  mdatp-nix = builtins.fetchTarball {
    url = "https://github.com/takilazy/mdatp-nix/archive/refs/tags/v0.1.0.tar.gz";
  };
in
{
  imports = [
    ./hardware-configuration.nix
    "${mdatp-nix}/module.nix"
  ];

  nixpkgs.config.allowUnfree = true;

  services.microsoft-defender.enable = true;

  # Keep the rest of your existing NixOS configuration.
}
```

Merge these settings into your existing configuration rather than replacing the entire file.

Apply the configuration:

```bash
sudo nixos-rebuild switch
```

For stronger reproducibility and supply chain security, pin both the repository revision and its Nix SHA256 hash.

### Option 2: Flake-based NixOS configuration

Add the repository to your flake inputs:

```nix
inputs.mdatp-nix.url = "github:takilazy/mdatp-nix";
```

Import the NixOS module and enable the service:

```nix
{
  imports = [
    inputs.mdatp-nix.nixosModules.default
  ];

  nixpkgs.config.allowUnfree = true;

  services.microsoft-defender.enable = true;
}
```

The `inputs` argument must be available to your configuration module, for example through `specialArgs`.

Alternatively, import the module directly in your flake's `nixosSystem` module list:

```nix
modules = [
  ./configuration.nix
  inputs.mdatp-nix.nixosModules.default

  {
    nixpkgs.config.allowUnfree = true;
    services.microsoft-defender.enable = true;
  }
];
```

Apply your configuration:

```bash
sudo nixos-rebuild switch --flake .#your-hostname
```

### Option 3: Manual installation

Clone the repository into your NixOS configuration directory:

```bash
sudo git clone \
  https://github.com/takilazy/mdatp-nix.git \
  /etc/nixos/mdatp-nix
```

Add the following to your existing `configuration.nix`:

```nix
{
  imports = [
    ./mdatp-nix/module.nix
  ];

  nixpkgs.config.allowUnfree = true;

  services.microsoft-defender.enable = true;
}
```

Apply the configuration:

```bash
sudo nixos-rebuild switch
```

### Verify installation

Check that the service is running:

```bash
systemctl status mdatp
```

Check the agent version and health:

```bash
sudo mdatp version
sudo mdatp health
```

An agent that has not yet been onboarded may report licensing or health issues. This is expected.

The `mdatp` CLI requires the NixOS module to be enabled because the vendor binaries depend on the runtime filesystem layout provided by the module.

## Module options

| Option | Type | Default |
|---|---|---|
| `services.microsoft-defender.enable` | Boolean | `false` |
| `services.microsoft-defender.package` | Package | Bundled package definition |

Minimal configuration:

```nix
services.microsoft-defender.enable = true;
```

The package option allows advanced users to provide a custom or overridden Microsoft Defender package.

## Onboarding

Open your organization's Microsoft Defender portal:

https://security.microsoft.com

Navigate to the endpoint onboarding settings, select Linux as the operating system and download the onboarding JSON file.

Install the file:

```bash
sudo install -o root -g root -m 0600 \
  mdatp_onboard.json \
  /etc/opt/microsoft/mdatp/mdatp_onboard.json
```

Restart the agent:

```bash
sudo systemctl restart mdatp
```

Allow the agent to initialize, then check its health:

```bash
sudo mdatp health
```

Verify licensing:

```bash
sudo mdatp health --field licensed
```

Expected output:

```text
true
```

The device should subsequently appear in the Microsoft Defender portal.

**Never commit onboarding or offboarding files to a repository or place them in the Nix store.**

## Passive mode

This integration is primarily intended for EDR-focused deployments.

If permitted by your organization's security policies, enable passive mode:

```bash
sudo mdatp config passive-mode --value enabled
```

Verify the agent status:

```bash
sudo mdatp health --field healthy
sudo mdatp health --field licensed
sudo mdatp health --field passive_mode_enabled
sudo mdatp health --field supplementary_events_subsystem
```

Expected output for the tested EDR-focused configuration:

```text
true
true
true
"ebpf"
```

Passive mode is not enforced by the NixOS module.

## EDR verification

After onboarding, verify that the device is sending telemetry to the Microsoft Defender portal.

### Process events

Run a simple command:

```bash
echo "MDE process telemetry test"
```

Query Advanced Hunting:

```kusto
DeviceProcessEvents
| where Timestamp > ago(1h)
| where DeviceName =~ "your-hostname"
| project Timestamp, DeviceName, FileName, ProcessCommandLine
| order by Timestamp desc
```

### Network events

Generate a benign outbound HTTPS connection:

```bash
curl -I https://example.com
```

Query Advanced Hunting:

```kusto
DeviceNetworkEvents
| where Timestamp > ago(1h)
| where DeviceName =~ "your-hostname"
| project Timestamp, DeviceName, RemoteIP, RemotePort, RemoteUrl
| order by Timestamp desc
```

### File events

Generate benign filesystem activity:

```bash
mkdir -p /tmp/mdatp-test

echo "MDE file telemetry test" \
  > /tmp/mdatp-test/test.txt

cp /tmp/mdatp-test/test.txt \
  /tmp/mdatp-test/copied.txt

mv /tmp/mdatp-test/copied.txt \
  /tmp/mdatp-test/renamed.txt

rm /tmp/mdatp-test/renamed.txt
```

Query Advanced Hunting:

```kusto
DeviceFileEvents
| where Timestamp > ago(1h)
| where DeviceName =~ "your-hostname"
| where FolderPath contains "mdatp-test"
| project Timestamp, DeviceName, ActionType, FileName, FolderPath
| order by Timestamp desc
```

Replace `your-hostname` with the device name shown in the Microsoft Defender portal.

Telemetry ingestion may take several minutes. Not every local operation necessarily produces a corresponding Advanced Hunting event.

## Security intelligence updates

Microsoft Defender security intelligence updates are managed independently of Nix package updates.

Check the current definitions:

```bash
sudo mdatp health --field definitions_version
sudo mdatp health --field definitions_status
```

Trigger a manual update:

```bash
sudo mdatp definitions update
```

Runtime definitions are stored outside the Nix store and persist across system rebuilds.

## Updating

### Standard NixOS configuration

Change the repository tag in `builtins.fetchTarball` to the desired release.

If a SHA256 hash is pinned, update it accordingly.

Apply the configuration:

```bash
sudo nixos-rebuild switch
```

### Flake-based configuration

Update the flake input:

```bash
nix flake update mdatp-nix
```

Rebuild your system:

```bash
sudo nixos-rebuild switch --flake .#your-hostname
```

### Manual installation

Update the local repository:

```bash
sudo git -C /etc/nixos/mdatp-nix pull --ff-only
```

Rebuild your system:

```bash
sudo nixos-rebuild switch
```

### Post-update verification

After updating, verify the agent:

```bash
systemctl status mdatp

sudo mdatp version
sudo mdatp health

sudo mdatp health --field supplementary_events_subsystem
```

Updating the NixOS configuration should not normally require repeating device onboarding. Runtime state and onboarding configuration are stored outside the Nix store.

However, upgrades and rollbacks between different Defender versions require additional validation.

## Architecture

The integration preserves the filesystem layout expected by Microsoft Defender while keeping vendor binaries immutable.

```text
/nix/store/
└── mdatp-<version>/
    └── opt/microsoft/mdatp/
        ├── sbin/
        ├── lib/
        ├── conf/
        ├── definitions/
        ├── resources/
        └── tools/

/opt/microsoft/mdatp/
├── sbin/        Read-only bind mount
├── lib/         Nix store symlink
├── conf/        Nix store symlink
├── definitions/ Nix store symlink
└── log/         Writable runtime directory

/etc/opt/microsoft/mdatp/
├── managed/
├── tmp/
└── mdatp_onboard.json

/var/opt/microsoft/mdatp/
├── definitions.noindex/
└── Persistent agent state

/var/log/microsoft/mdatp/
└── Runtime logs
```

The read-only bind mount preserves the executable paths expected by Microsoft Defender without copying vendor binaries into mutable system directories.

Service-local bind mounts provide compatibility paths for selected libraries and utilities expected by the eBPF sensor.

The module does not globally replace system libraries or modify the operating system identity.

## Known limitations

### Real-time antivirus protection

Real-time antivirus protection has not passed functional testing.

The agent reports that real-time protection is available, but automatic detection of the EICAR test file was not observed during testing.

On-demand scanning and quarantine have been successfully tested.

Service-local bind mounts introduce a separate mount namespace, which may affect fanotify-based real-time protection. The exact cause has not been confirmed.

This integration should not be relied upon as the sole antivirus protection mechanism.

### Network Protection

EDR network telemetry has been verified.

Microsoft Defender Network Protection and its associated netfilter integration are not currently configured by the NixOS module.

Network telemetry must not be confused with active network traffic enforcement.

### Kernel diagnostics

Some vendor diagnostics assume a conventional Linux filesystem layout.

Warnings related to kernel configuration files, boot devices or conventional library paths may occur on NixOS.

Successful eBPF initialization and telemetry ingestion have been observed despite some of these warnings.

### Platform updates

Microsoft Defender platform updates are managed through the Nix package definition rather than a conventional Debian or RPM package manager.

Vendor-managed platform upgrades and other features that assume a writable installation directory have not been validated.

### Rollbacks

NixOS configuration rollbacks do not automatically roll back mutable Microsoft Defender runtime state.

Compatibility between older agent binaries and newer persistent state has not been validated.

## Supply chain security

Microsoft Defender binaries are downloaded directly from Microsoft's official Ubuntu 24.04 production repository.

The repository does not redistribute proprietary Microsoft Defender binaries.

The update script verifies:

- The pinned Microsoft GPG signing key fingerprint.
- The repository's InRelease signature.
- Repository metadata freshness.
- Metadata expiration when provided by the repository.
- The package index SHA256 checksum.
- The upstream package SHA256 checksum.
- Version monotonicity.
- Consistency of existing source metadata.

The trusted Microsoft signing key fingerprint is:

```text
BC528686B50D79E339D3721CEB3E94ADBE1229CF
```

Package indexes are downloaded using the repository's Acquire-By-Hash mechanism.

Package metadata is updated atomically. Automatic downgrades and unexpected same-version hash changes are rejected.

Signing key rotation requires manual review.

The updater currently rejects repository metadata older than seven days.

## Automated updates

GitHub Actions periodically checks Microsoft's production repository for new Microsoft Defender releases.

When a new version is available, the workflow:

1. Verifies the Microsoft repository signature.
2. Verifies the pinned signing key fingerprint.
3. Validates repository metadata freshness.
4. Verifies the package index checksum.
5. Downloads and verifies the new package.
6. Updates `sources.json`.
7. Builds the updated Nix package.
8. Creates a pull request.

Updates require manual review before merging.

Successful builds do not guarantee runtime compatibility.

## Development

Clone the repository:

```bash
git clone https://github.com/takilazy/mdatp-nix.git

cd mdatp-nix
```

### Build with flakes

```bash
nix build .#mdatp
```

### Build without flakes

```bash
nix-build
```

### Run flake checks

```bash
nix flake check --print-build-logs
```

### Format Nix files

```bash
nix fmt -- \
  flake.nix default.nix package.nix module.nix
```

### Run the updater manually

Enter a development shell:

```bash
nix-shell -p \
  curl gnupg jq gzip dpkg xxd shellcheck
```

Check and run the update script:

```bash
shellcheck update.sh

./update.sh
```

Review any changes:

```bash
git diff -- sources.json
```

## Repository structure

```text
.
├── .github/
│   └── workflows/
│       ├── build.yml
│       └── update.yml
├── keys/
│   └── microsoft.asc
├── .gitignore
├── default.nix
├── flake.lock
├── flake.nix
├── module.nix
├── package.nix
├── sources.json
├── update.sh
├── LICENSE
└── README.md
```

## Troubleshooting

### Check service status

```bash
systemctl status mdatp
```

### Inspect service logs

```bash
sudo journalctl -u mdatp -b
```

### Check agent health

```bash
sudo mdatp health
```

### Check connectivity

```bash
sudo mdatp connectivity test
```

### Verify the executable mount

```bash
findmnt /opt/microsoft/mdatp/sbin
```

The vendor binary directory should be mounted read-only.

### Check the supplementary event subsystem

```bash
sudo mdatp health --field supplementary_events_subsystem
```

Expected output for the tested configuration:

```text
"ebpf"
```

### Inspect sensor statistics

```bash
sudo mdatp diagnostic event-provider-statistics

sudo mdatp diagnostic ebpf-statistics
```

### Check failed systemd units

```bash
systemctl --failed
```

## Reporting issues

When reporting an issue, please include:

- NixOS version.
- Kernel version.
- CPU architecture.
- Microsoft Defender version.
- Relevant systemd logs.
- Relevant agent health information.
- Whether the issue occurs after installation, reboot or configuration rebuild.

Useful commands:

```bash
nixos-version
uname -r
uname -m
sudo mdatp version
sudo mdatp health
sudo journalctl -u mdatp -b
```

Remove sensitive information before submitting logs, including organization identifiers, device identifiers, authentication tokens, onboarding data and internal network details.

## Contributing

Contributions, compatibility reports and reproducible bug reports are welcome.

Please test changes in an isolated environment whenever possible.

Changes affecting executable paths, bundled libraries, systemd services, persistent state or the upstream verification process require particular care.

## Roadmap

- [x] Native Nix package.
- [x] Declarative NixOS module.
- [x] Microsoft Defender onboarding.
- [x] Persistent device identity.
- [x] eBPF sensor integration.
- [x] Process telemetry.
- [x] Network telemetry.
- [x] File telemetry.
- [x] Passive mode.
- [x] Security intelligence updates.
- [x] On-demand scanning and quarantine.
- [x] Reboot validation.
- [x] Cryptographically verified package updater.
- [ ] End-to-end automated release update validation.
- [ ] Automated NixOS VM integration tests.
- [ ] Additional NixOS release compatibility testing.
- [ ] Cross-version upgrade and rollback validation.
- [ ] Real-time protection investigation.
- [ ] Network Protection integration.
- [ ] Device Isolation validation.
- [ ] ARM64 support investigation.

## Disclaimer

This is an independent community project. It is not affiliated with, endorsed by, or supported by Microsoft.

NixOS is not an officially supported Microsoft Defender for Endpoint distribution.

This project is primarily focused on experimental EDR integration and is not a replacement for a fully supported endpoint protection deployment.

Use this integration at your own risk. Validate it in an isolated environment and obtain appropriate organizational approval before deploying it to production systems.

## License

The packaging and integration code is licensed under the MIT License.

Microsoft Defender for Endpoint and its bundled components remain subject to their respective upstream licenses and terms.

Proprietary binaries are not distributed by this repository.

Microsoft, Microsoft Defender and Microsoft Defender for Endpoint are trademarks of the Microsoft group of companies.
