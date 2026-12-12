# Instagram login

**Languages:** [English](instagram-login.md) | [Português (Brasil)](instagram-login.pt-BR.md)

> Available on **Android** only.

## Why this exists

Instagram stopped showing many reels and posts to people who are not logged
in. When the app tried to download one of those links, Instagram answered with
an empty response and the app showed an error, even for public videos.

With login, the app reaches Instagram as **you**. It can download anything you
can see when you open the link in the Instagram app.

## What it is for

- Downloading reels and videos that require login.
- Downloading videos from private accounts **you follow**.
- Avoiding the *"Instagram requires login to release this content"* error.

Login is **not** needed for everything. Links that already work without an
account keep working as before.

## How to use it

There are two ways to log in.

### Option 1: when the app asks

1. Paste or share an Instagram link into the app.
2. If the app says *"O Instagram exige login para liberar este conteúdo"*
   (Instagram requires login), tap **Entrar no Instagram** (Log in to
   Instagram).
3. Instagram's official login page opens. Enter your username and password
   (and the verification code, if you use two-factor authentication).
4. The page closes by itself once you are logged in, and the app **retries the
   same link** automatically.

### Option 2: from Settings

1. Open **Configurações** (Settings).
2. On the **Conta do Instagram** (Instagram account) card, tap **Entrar**
   (Log in).
3. Log in on Instagram's page. When you are done, the card shows
   **Conectada** (Connected).

### Logging out

In **Settings > Instagram account**, tap **Sair** (Log out). The app deletes
the saved session and Instagram's cookies from the device.

## Privacy and security

- **The app never sees your password.** You type it into Instagram's own page;
  the app keeps only the session created after login (the *cookies*), the same
  way a browser does.
- The session is stored **only on your device**, in the app's private folder.
  It is not sent to any server other than Instagram itself.
- The login page can only navigate to Instagram and Facebook (for people who
  log in with a Facebook account).
- Tapping **Log out** deletes the session.

## Common problems

### "Instagram refused access even with your account connected"

The session may have expired, or your account cannot see the post (for
example, a private account you do not follow). Check that you can open the
post in the Instagram app, then tap **Entrar novamente no Instagram** (Log in
to Instagram again).

### "There is no video in this post"

This error used to appear on photo-only posts. The app now downloads photos
and carousels; update the app. See the
[Instagram photos and carousels](instagram-photos.md) guide.

### The login page asks for a confirmation or a code

That is Instagram's security check. Finish it on the page; the app carries
on by itself afterwards.

### Instagram rate-limited the requests

Many downloads in a row can make Instagram limit your account for a while.
Wait a few minutes before trying again.

## Debug reports

When a link requires login and you are **not** logged in, the app does not
create a debug report, because that is expected. If the error happens **while
logged in**, a report is created as usual under **Settings > Debug reports**
and can be sent to GitHub.

## Responsible use

Use your own account and download only content you are allowed to use or
share. Respect Instagram's terms of use and the creators' rights.
