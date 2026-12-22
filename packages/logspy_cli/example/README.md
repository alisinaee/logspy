# logspy_cli example

```sh
dart pub global activate logspy_cli
logspy use 192.168.1.20:6752
```

## Find out why a tester's app failed

```sh
logspy devices --user u_82
logspy errors u_82
logspy network u_82 --failed
logspy report u_82 --out bug.md
```

## Catch it as it happens

```sh
logspy track on u_82
logspy wait u_82 --request /checkout --timeout 5m --json
```

## Use it in a script

```sh
logspy devices --json | jq -r '.[] | select(.tracking == "on") | .address'
```

## Give it to your AI agent

```sh
cd my_flutter_app
logspy agent install claude --dry-run
logspy agent install claude
```
