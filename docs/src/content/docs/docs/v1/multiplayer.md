---
title: Multiplayer
description: Join a server, host friends, share a world, and manage players.
---

Multiplayer shares a world between clients. Use compatible Setonix versions on the host and clients. The connection negotiates a protocol version; update the client or server if there is no compatible version.

## Join a game

1. Open **Servers** on the home screen.
2. Choose a saved server under **Your servers**, a nearby **LAN** game, or an entry from **Browse**. Use **Add** to enter an address yourself.
3. Select the server to inspect its description and players, then choose **Play**.
4. If requested, choose a local [account](/docs/v1/accounts/) to authenticate.

An address can identify a WebSocket server or a Swamp room. For direct connections, the usual port is `28006`. Use **Secure**/`wss://` for a public server with TLS. Browsers may block plaintext connections from an HTTPS page.

For Swamp, open the host's invitation or paste the entire link into **Address**. Setonix tries to join as a guest first. If the relay requires a token, check the server address in the prompt before entering it. The game host may separately ask you to choose a Setonix account.

The public directory is also available at [servers.setonix.world](https://servers.setonix.world). Configure directory sources under **Settings → Server lists**. Loading the default list is optional; manually added servers do not require it.

## Host from the app

Open a local game and choose **Players → Multiplayer**. Select a transport and choose **Start**.

| Transport | Setup |
| --- | --- |
| Web Socket | In a native app, choose a port. Friends on the same network connect to your machine's address. Remote access also needs suitable firewall and router configuration. |
| Swamp | In a browser or native app, enter the Swamp server address without a room. If the server restricts room creation, enter a token with hosting permission. |

Copy the connection URL from the multiplayer panel. The host must keep the app and world open. Use **Stop** to end the hosted session. For an independent host, use the [dedicated server](/docs/v1/server/).

### Swamp access tokens

Use **Remember token for this server** to save a token in secure storage after a successful connection. Setonix keeps separate tokens for hosting and joining. Clear the checkbox the next time you connect with that token to forget it. The invitation includes the room key, so share it only with players you trust. It does not contain your access token.

To let guests join while restricting room creation, configure a Swamp authentication source with `SWAMP_AUTH_REQUIRE_CONNECTION=false` and `SWAMP_AUTH_REQUIRE_CREATE=true`. See the [Swamp authentication settings](https://swamp.linwood.dev/docs/v1/setup/#authentication).

## Required packs

If a server uses packs that are not installed locally, Setonix shows the missing packs and any available download sources. Choose **Download selected** or **Download all**, then reconnect. Pack identifiers are checked against the downloaded archive; a different build is not interchangeable simply because its name matches.

If no download is offered, ask the host for the exact `.stnx` pack and import it from **Library**. Only download content from sources you trust.

## Players and moderation

The in-game multiplayer panel lists connections and players. Depending on your permissions, you can rename players, kick them, ban them with a reason and duration, manage game or server roles, and inspect or remove active bans. A kick ends a connection; a ban prevents the registered identity from reconnecting until it expires or is removed.

Dedicated servers support multiple roles per account and enforce role priorities for moderation. See [roles and permissions](/docs/v1/server/permissions/). Game roles are separate, mode-defined values.

## Disconnect and recover

Use **Disconnect** or return **Home** to leave. After an unexpected disconnect, use **Reconnect** or select the server again. An origin-mismatch message means the server's configured identity differs from the address you joined; ask its owner to correct the public address. See [troubleshooting](/docs/v1/troubleshooting/) for connection, pack, and authentication errors.
