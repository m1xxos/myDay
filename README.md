<div align="center">
  <img src="docs/images/icon.png" width="96" alt="">
  <h1>MyDay</h1>
  <p>A visual work journal for macOS.<br>Find the window you closed, replay a session, or turn the day into Markdown.</p>
  <p><strong><a href="https://github.com/m1xxos/myDay/releases/download/v1.0.0/MyDay-v1.0.0-macOS.zip">Download MyDay 1.0 for Apple Silicon</a></strong> · <a href="#getting-started">Setup</a> · <a href="#where-your-data-goes">Privacy</a> · <a href="#mcp-integration">MCP</a></p>
  <p>macOS 14+ &nbsp;·&nbsp; Russian interface &nbsp;·&nbsp; SwiftUI &nbsp;·&nbsp; MIT</p>
</div>

![MyDay timeline for a sample Friday, with time by category and a chronological list of work sessions](docs/images/timeline.png)

## Pick up where you left off

You spent the morning debugging an import, switched to a call, and came back to a dozen open tabs. Select the morning block in MyDay and scrub through its frames to find the test case you were looking at.

MyDay periodically captures the display containing the active window. It skips idle periods, filters out near-identical frames, and groups activity into sessions. The default capture interval is 20 seconds. A session gives you a sample of what happened between two times, so brief changes can slip through.

- **During the day**, pause recording from the menu bar or open a session to inspect its apps and window titles.
- **At the end of the day**, play a timelapse, review the category breakdown, and copy a Markdown journal into Obsidian.
- **At the end of the week**, switch to the weekly or monthly report to compare days and see which apps took the most time.

![Weekly report for the same sample project, showing activity across days and categories](docs/images/week.png)

*Both screenshots use sample activity from a fictional cycling map project.*

## Getting started

1. [Download the ZIP](https://github.com/m1xxos/myDay/releases/latest), unzip it, and move **MyDay.app** into **Applications**. The build is ad hoc signed and has no Apple notarization. macOS may ask you to approve it under **System Settings → Privacy & Security**.
2. Open MyDay and grant **Screen Recording** access when prompted. Reopen the app if macOS asks. Recording starts automatically once permission is available.
3. Leave the default **Нативный (Без ИИ)** mode selected to start without a model. The first activity block can take about ten minutes to appear.
4. To start MyDay automatically, open **Настройки → Общие** and enable **Запускать MyDay при входе**. The switch takes effect immediately.

## Where your data goes

MyDay keeps its SQLite journal and captured frames under `~/Library/Application Support/MyDay/`. In Settings, choose a frame storage limit, a retention period, or both. Frame cleanup and journal history are separate.

A capture can include other windows and notifications on the same display. MyDay tries to recognize private browser windows from their titles. Pause recording before opening sensitive material.

### Optional summaries with LM Studio

Start the local server in [LM Studio](https://lmstudio.ai/), load an instruction model, and select **Локальный ИИ (LM Studio)** in MyDay. Use **Проверить соединение** to check the connection, then choose the model.

The default endpoint is `http://127.0.0.1:1234/v1`. Text analysis can send window titles and text extracted by Apple Vision to that endpoint. Vision-assisted analysis can also send selected images and requires a vision model. If you enter a remote endpoint, that data leaves your Mac.

## MCP integration

The included read-only server lets an assistant answer questions such as *“Which time blocks did I spend on development last Friday?”* The client receives the tool results, so use a client you trust with activity metadata.

From the repository root, with [uv](https://docs.astral.sh/uv/) and Codex installed, run

```sh
codex mcp add myday -- "$(command -v uv)" run "$PWD/scripts/myday_mcp.py"
```

Other stdio clients can run the same script with absolute paths. Dates use local time and `YYYY-MM-DD` format. Omit dates to query today.

| Tool | Input | Result |
| --- | --- | --- |
| `get_activity_blocks` | `start_date`, `end_date` (inclusive) | Overlapping cards in order, with IDs, original timestamps, UTC offsets and categories |
| `get_day_summary` | `day` | Card and frame counts, total card duration and seconds by category |
| `get_app_usage` | `day` | Apps ranked by recorded seconds |

## Build from source

Use Swift 6 and the macOS SDK. The packaging script closes any running MyDay instance and replaces the bundle in the checkout.

```sh
git clone https://github.com/m1xxos/myDay.git
cd myDay
swift test
bash scripts/create_app_bundle.sh
open MyDay.app
```

[MIT License](LICENSE)
