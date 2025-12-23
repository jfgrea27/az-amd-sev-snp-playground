# Enclave playground

An `AMD SEV-SNP` playground on Azure.

This repository will stand up the following

```sh
# standup cpu AMD SEV-SNP
just tf-cpu
# standup gpu AMD SEV-SNP (careful this is expensive!)
just tf-gpu
```

## Requirements

Please install the dependencies in `flake.nix` if you don't use `direnv` and `NixOS`. Otherwise, you can simply `cd` into this repository and the environment will be set up for you.

## Remote Attestation

One of the key reasons for using TEEs is the ability to carry out remote attestation to validate the authenticity and tamper-proofness of enclaves.

This section describes how to achieve this.
