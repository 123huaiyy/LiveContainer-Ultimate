# LiveContainer Max · unsigned experiment

Uses code from [LocalDevVPN](https://github.com/jkcoxson/LocalDevVPN/tree/7b4ebe74c42ec05a02f91b44c62c42b1cfd9240d) by SideStore Team, Stossy11, Magesh K and contributors. Copyright 2025 SideStore Team. See LocalDevVPN/LICENSE and LICENSE-old, also bundled with the app.

Max builds the upstream Swift provider and constants from source without changing forwarding. It supplies separate bundle identifiers, an additional shared app group, a system VPN controller in Settings and experimental packaging. The controller uses system preferences and NEVPNStatus. It does not silently replace another VPN. Disconnect existing VPNs first.

This is an unsigned engineering artifact. No provisioning profiles or distribution keys are included. The host and TunnelProv require separate registered identifiers and compatible profiles from the same team. Both need packet-tunnel-provider and the shared tunnel group. The host also requests Personal VPN. Apple's free Personal Team cannot provision these capabilities. Do not install over Ultimate. The remaining LC extensions also require signing. No store auto-start or on-device refresh is claimed.

Apple TN3120 cautions against local packet reinjection. Review before any deployment. No release or feed is produced.
