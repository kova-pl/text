<p><a href="https://github.com/kova-pl/kova"><img src="https://raw.githubusercontent.com/kova-pl/kova/main/assets/brand/kova-logo.svg" alt="Kova" width="44" /></a></p>

# kova-pl/text

> **Experimental:** Kova and its ecosystem packages are under active early development. APIs, syntax, tooling, and binary formats may change without notice and are not yet recommended for production use.

Pure-Kova text processing, structured document, and editing primitives. This repository provides persistent document models, deterministic editing transactions, Unicode segmentation and typography rules, math and syntax formatting, and local storage and export packages.

## Unicode Data

The vendored [`tools/unicode16`](./tools/unicode16) pipeline pins Unicode
16.0.0 UCD inputs, their byte sizes and SHA-256 digests, and deterministic
golden lookup tables. The existing Unicode 17.0.0 data under
[`x/text/rules`](./x/text/rules) is independent and remains the runtime
segmentation source.

The UCD inputs and generated Unicode 16.0.0 artifacts are distributed under
the [Unicode License V3](./x/text/rules/UNICODE-LICENSE.txt) (`Unicode-3.0`);
see [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md). Verify the complete
pipeline offline, including byte-for-byte regeneration and tamper rejection,
with:

```bash
bash tests/unicode16/run_tests.sh
```

## Governance & Licensing

Original Kova code and documentation are available under [Apache 2.0](./LICENSE-APACHE) or [MIT](./LICENSE-MIT) at your option (`Apache-2.0 OR MIT`). See [LICENSE](./LICENSE).
See the [governance](https://github.com/kova-pl/.github/blob/main/GOVERNANCE.md), [contribution guide](https://github.com/kova-pl/.github/blob/main/CONTRIBUTING.md), [AI policy](https://github.com/kova-pl/.github/blob/main/AI_POLICY.md), and [trademark and brand artwork policy](https://github.com/kova-pl/.github/blob/main/TRADEMARK.md).

Third-party components and data files retain their original licenses; see [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md).
