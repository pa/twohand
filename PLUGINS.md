# Writing a Padsnap plugin

A plugin is a folder with a `plugin.json` and a program in any language. Padsnap handles the hotkey, the gestures, the cards and the motion. Your plugin answers two questions.

## plugin.json

```json
{
  "api": 1,
  "id": "hello",
  "name": "Hello",
  "icon": "hand.wave",
  "run": ["main.sh"]
}
```

| Field | Required | What it is |
|---|---|---|
| `api` | yes | Always `1` for now. |
| `id` | yes | Lowercase letters, digits and dashes. |
| `name` | yes | Shown in Settings and the launcher. 40 characters at most. |
| `run` | yes | An executable file in this folder, then any arguments. |
| `icon` | no | An [SF Symbols](https://developer.apple.com/sf-symbols/) name. |
| `description`, `version`, `author` | no | Padsnap shows the description before someone adds the plugin. |

## The two questions

Padsnap starts your program once per question, in your plugin's folder. It adds one word to the arguments and sends JSON to standard input.

**`list`** gets `{"app": "com.google.Chrome"}`, the app in front. Print the cards:

```json
{"items": [{"id": "1", "title": "Say hello", "detail": "Optional", "symbol": "star"}]}
```

`symbol` is an SF Symbols name. Use `image` instead for a picture file in your folder. Padsnap shows up to 100 cards.

**`pick`** gets `{"item": "1", "app": "com.google.Chrome"}`. Do the work, then exit.

Answer within 5 seconds. To report a problem, print one line to standard error and exit with a code other than 0.

## Example

`main.sh`, after `chmod +x main.sh`:

```sh
#!/bin/sh
if [ "$1" = list ]; then
  echo '{"items": [{"id": "1", "title": "Say hello"}]}'
else
  say hello
fi
```

## Try it

```sh
Padsnap.app/Contents/MacOS/padsnap --check path/to/hello
```

Then open Padsnap Settings, choose Add from Folder, and set a hotkey for your plugin. Padsnap links to your folder, so your edits work straight away.

## Share it

Push the folder to a Git repository with `plugin.json` at the top. Others choose Add from Git in Padsnap Settings and enter `you/hello`, or `you/hello#v1.0` for a tag. Padsnap keeps the exact commit they approved, and asks again before every update.

## What a plugin can do

A plugin is an ordinary program. It can read files and use the internet, like any app. It does not get Padsnap's Accessibility or Screen Recording access; if it needs those, macOS asks for them separately.
