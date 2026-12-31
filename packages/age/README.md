# age

[age](https://age-encryption.org), installed by mise (`age = "latest"` in
`.config/mise/conf.d/age.toml`, aqua's `FiloSottile/age`: the same on macOS and Debian): `age`
encrypts a file to public keys, `age-keygen` makes a key pair.

anfs uses it for a host's own key, the one that reads the organisations' secrets (anfs/vsm's
`vsm key create`, sardine anfs-ftkl4 Q3): a 0600 file that never leaves the host, whose public half
(`age1...`) each organisation's store lists as a reader. fnox decrypts with its own age library,
so `age` itself is for a person's hands:

```sh
ppm install anfs/age
age-keygen -y ~/.local/state/anfs/tools/vsm/age.key   # this host's public key (vsm key show)
```

`ppm remove anfs/age` removes the tools, never a key made with them.
