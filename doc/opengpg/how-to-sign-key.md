# How to sign a key

```
gpg --edit-key <key>
```

Mark all known uids for signing in interactive mode.

```
> uid 1
> uid 2
```

Sign and save the modified key.

```
> sign
> save
```

Export and send it back to the owner.

```
gpg -a --export <key> > key.gpg
```

