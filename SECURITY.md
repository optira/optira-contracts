# Security policy

## Reporting a vulnerability

Report vulnerabilities privately by email to **team@optira.finance**, with a subject line that starts with `[SECURITY]`.

Do not report a vulnerability in a public GitHub issue, a pull request, a discussion or any other public place.

Please include:

- the contract and the address affected, or the file and line;
- a description of the issue and its impact;
- the steps to reproduce it, ideally a Foundry test against this repository (a fork of mainnet if needed);
- any suggested fix;
- how you want to be credited, if at all.

Do not test against mainnet contracts in a way that can affect other users' funds. Use a local fork.

## Scope

In scope: the contracts in [`src/`](src/), deployed on Ethereum mainnet at the addresses in [`DEPLOYMENT.md`](DEPLOYMENT.md): DeFiHub, ModuleRegistry, Treasury, SafeWalletFactory, SafeModuleSetup, and the two registered modules TokenModule and GenericSwapModule, with the libraries and base contract they are built from.

The reference `GenericSwapModule` contract in `src/modules/common/GenericSwapModule.sol` is not part of this deployment; reports about it are welcome, but they do not concern live code.

Out of scope: the libraries in `lib/` (OpenZeppelin Contracts, Safe Smart Account, forge-std), Uniswap's Permit2, the Safe contracts, tokens and other protocols' own contracts, Optira's website, APIs and off-chain routing engine. The known limitations listed in [`SECURITY_MODEL.md`](SECURITY_MODEL.md#known-limitations) and the findings summarised in [`audits/defihub-review.md`](audits/defihub-review.md) are not new findings.

## Bug bounty

There is no bug bounty program at this time.

## What we do

We read every report sent to the address above. We may ask you for more details. We make no promise about response or fix times.

We ask you to keep the report confidential until a fix or mitigation is in place, or until we agree on disclosure with you.

## Good faith

We will not pursue reporters who act in good faith: who report privately, avoid harm to users and their funds, avoid privacy violations and service disruption, and do not exploit an issue beyond what is needed to show it. This statement is not a legal agreement and does not waive anyone's rights.
