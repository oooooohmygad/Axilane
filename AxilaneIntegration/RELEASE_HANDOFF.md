# Axilane release handoff — v1.0.0

Current operational status, not release authorization. Earlier README entries are historical.

- Main 4de9e3a0ed371c8a5d97dd0b43bcdded582ff761 contains merged version and IPA validation changes.
- Device and transient IPA check [47751411792](https://github.com/oooooohmygad/Axilane/actions/runs/47751411792) and simulator check [47751416580](https://github.com/oooooohmygad/Axilane/actions/runs/47751416580) succeeded.
- Version 1.0.0, build 370; temporary unsigned archive 17,517,336 bytes. It was deleted after validation. No downloadable IPA or release was created.
- Public CI does not read MFi credentials. Passing compile/IPA-layout checks do not establish MFi or signing success.
- Historical jihe-baseline still contains the original identity files. Treat the historical private key as exposed. A clean current tree does not remediate old objects, PR refs, forks or copies.

## Owner-controlled prerequisites (not yet verified)

1. Restrict exposed repository and arrange revocation/replacement with the authorized accessory credential issuer. Review all historical refs and retained copies; deleting branches alone is insufficient.
2. Confirm authorization to distribute the original private-source-derived code and third-party themes/assets. Preserve notices and applicable license obligations.
3. Replace the three existing MFi Secret values with authorized remediated material using the same names in repository settings. Do not paste them into chat or commit them. Do not set AXILANE_MFI_REMEDIATED=true before actual remediation. This flag is an owner declaration, not proof.
4. In a private trusted environment, dispatch MFi identity preflight from main. The native self-test checks encoding and leaf/key pairing, not chain trust or real accessory acceptance.
5. Select distribution/signing route. Apple-signed distribution requires appropriate signing identity, app and widget provisioning, App Group and Keychain entitlements. An unsigned layout test is not installability proof. Use authorized per-device accessory credential provisioning; never distribute a shared private key inside a public IPA.
6. Perform real-device CarPlay/MFi, shared data, instrument, vehicle and BLE acceptance. Only after verified signing, rights and security review should a separate authorized release workflow retain the IPA, compute final SHA256/size and publish v1.0.0.

No local Xcode build is required for the existing cloud compile/IPA validation. Current connector cannot change repository visibility, delete refs, manage secrets or create releases. Do not use placeholder releases or publish temporary validation archives.
