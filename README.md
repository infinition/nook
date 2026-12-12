<div align="center">

<img src=".github/nook.png" alt="Nook" width="160">

# Nook

**Lightweight macOS bottom-right corner drawer for GitHub activity across hundreds of repositories. Progressive corner reveal animation, iOS-style notification badges, issues and pull requests grouped by repo, new stars, followers and unfollowers, and optional failing workflow alerts.**

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![CI](https://github.com/infinition/nook/actions/workflows/ci.yml/badge.svg)](https://github.com/infinition/nook/actions/workflows/ci.yml)
[![Release](https://github.com/infinition/nook/releases/latest)](https://github.com/infinition/nook/releases)

[English](#english) | [Français](#francais)

</div>

---

<a name="english"></a>

## English

Managing dozens or hundreds of GitHub repositories makes it easy to miss new issues, pull requests, star surges, follower changes, or broken CI runs without living inside browser tabs.

Nook places an unobtrusive, Quick Note-inspired drawer in the bottom-right corner of your Mac. Push your cursor into the corner to peek and spring it open smoothly, click outside or press Escape to tuck it cleanly away, and track everything with iOS-style unread badges and an extensible icon rail ready for future providers.

<div align="center">
<img src="docs/screenshots/drawer_inbox.png" alt="Nook GitHub inbox grouped by repository" width="270">
&nbsp;
<img src="docs/screenshots/drawer_activity.png" alt="Nook stars by repository and followers diff" width="270">
&nbsp;
<img src="docs/screenshots/drawer_workflows.png" alt="Nook failing workflows monitor" width="270">
</div>

<p align="center"><i>Issues and pull requests grouped by repository (left), incremental stars and followers/unfollowers tracking (center), and optional failing workflows check (right).</i></p>

### Features

- **Progressive bottom-right corner drawer**: glides out smoothly as your cursor enters the bottom-right corner (with configurable speed: Fast, Balanced, or Deliberate), optionally displays a compact ambient pill with an iOS-style unread badge when updates arrive, and dismisses cleanly when clicking outside or pressing Escape.
- **Built for hundreds of repositories**: uses GitHub's GraphQL API rather than per-repository REST loops. Issues and pull requests across all owned repos load in a single search query, grouped intelligently by repository name and directly clickable.
- **Stars by repository, new followers, and unfollowers**: maintains a local baseline snapshot (`~/Library/Application Support/Nook/github_snapshot.json`) to surface exact star deltas per repository (`+6`, `+3`), newly gained followers, and unfollowers between syncs.
- **Optional failing workflows monitor**: toggleable CI check across your 20 most recently pushed repositories in a single GraphQL request, linking directly to the failing run logs.
- **Flexible refresh and manual sync**: configurable schedule (`15 min`, `30 min`, `1 h`, `3 h`, `6 h`, or `Manual`) with automatic pause on display sleep, system sleep, and screen lock, plus a one-click manual refresh button in the drawer header.
- **Secure credential handling**: stores optional Personal Access Tokens strictly in the macOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) or reads an existing `gh auth token` session in memory. Never writes tokens to disk or logs.
- **Extensible provider rail**: icon tab bar with iOS-style badges engineered around a modular provider architecture so additional services (Reddit, RSS, etc.) can be added cleanly alongside GitHub.
- **Native integration**: optional menu bar toggle icon, Launch at Login (`SMAppService`), bilingual English and French interface (`locales/en.json`, `locales/fr.json`), and zero Accessibility or Screen Recording permissions required.

### Resource Efficiency

| Mechanism | Behavior |
| :--- | :--- |
| **Zero mouse polling** | Corner detection uses an event-driven `NSTrackingArea` in a `14 x 14 pt` bottom-right sensor (`0.0%` CPU while working). |
| **Lazy drawer teardown** | The SwiftUI `NSHostingController` is released immediately after the close animation completes so resting RAM stays minimal. |
| **GraphQL batching** | Queries issues, PRs, and recent CI status in 1 to 2 GraphQL requests regardless of whether you own 10 or 500 repositories. |
| **Coalesced timer & sleep pause** | Single `DispatchSourceTimer` with generous leeway (`10%`, up to `5 min`) that pauses automatically on sleep and screen lock. |

### Installation (macOS 14+)

1. Download the latest `Nook-x.y.z-macos-arm64.dmg` (or `.zip`) from the [Releases](https://github.com/infinition/nook/releases) page.
2. Drag `Nook.app` into `/Applications`.
3. Because open-source release builds are ad-hoc signed without a paid Apple Developer certificate, clear the macOS quarantine attribute once in Terminal:
   ```bash
   xattr -cr /Applications/Nook.app
   ```
4. Launch `Nook.app`. If you already use `gh` CLI (`gh auth login`), Nook connects automatically. Otherwise, open Settings inside the drawer and paste a GitHub Personal Access Token (stored in macOS Keychain).

Tip: if macOS Quick Note is assigned to your bottom-right corner, disable it in **System Settings > Desktop & Dock > Hot Corners** so Nook owns that corner cleanly.

### Build from source

Requires macOS 14+ and Xcode Command Line Tools (`swift` 6+).

```bash
git clone https://github.com/infinition/nook.git
cd nook
swift test
./scripts/build_app.sh --install
open /Applications/Nook.app
```

To package a distributable `.dmg`, `.zip`, and SHA-256 checksums:

```bash
./scripts/build_app.sh --dmg
```

### Architecture

- `Sources/NookCore/Models`: provider descriptors, GitHub work items, workflow failures, social diff models, and persisted settings.
- `Sources/NookCore/Services`: `KeychainTokenStore` (macOS Keychain + in-memory `gh` CLI fallback), `GitHubService` (GraphQL client and offline-testable parsers), `GitHubDiffEngine` (incremental star and follower/unfollower diffing), and `GitHubSnapshotStore`.
- `Sources/NookCore/Engine`: `CornerGeometry` (progressive bottom-right reveal curve and multi-monitor clamping), `PowerStateMonitor`, and `NookCoordinator`.
- `Sources/NookCore/UI`: `CornerDrawerController` (AppKit corner sensor, progressive peek ear, animated floating panel), `NookMenuBarController`, and `NookDrawerView`.
- `Sources/NookCore/Localization` & `locales/`: externalized `en.json` and `fr.json` tables with unit-tested parity.

### Legal Notice

Nook is an independent open-source project licensed under the [MIT License](LICENSE). It is not affiliated with, endorsed by, or sponsored by Apple Inc. or GitHub, Inc. macOS is a trademark of Apple Inc.; GitHub is a trademark of GitHub, Inc.

---

<a name="francais"></a>

## Français

Avec des dizaines ou des centaines de dépôts GitHub, il est facile de manquer un nouvel issue, une pull request, un pic de stars, un abonnement ou un workflow en échec sans garder des onglets ouverts en permanence.

Nook installe un tiroir discret dans le coin inférieur droit de ton Mac, inspiré de Note rapide : il apparaît progressivement quand tu enfonces le curseur dans le coin, se referme proprement dès que tu cliques ailleurs ou appuies sur Échap, et centralise tes alertes avec des badges style iOS et une barre d'icônes pensée pour accueillir d'autres services par la suite.

### Fonctionnalités

- **Tiroir progressif dans le coin inférieur droit** : sortie fluide à l'approche du coin bas-droit (sensibilité réglable : Rapide, Équilibrée, Posée), pastille discrète optionnelle avec compteur iOS lorsqu'il y a du nouveau, et fermeture animée au clic extérieur ou via Échap.
- **Conçu pour des centaines de dépôts** : repose sur l'API GraphQL de GitHub plutôt que sur une boucle par dépôt. Tous les issues et pull requests ouverts remontent en une requête, groupés intelligemment par dépôt et cliquables directement.
- **Stars par dépôt, nouveaux abonnés et désabonnements** : conserve un instantané local (`~/Library/Application Support/Nook/github_snapshot.json`) pour afficher le delta exact de stars par dépôt, les nouveaux abonnés et les personnes qui se désabonnent.
- **Suivi optionnel des workflows en échec** : option activable vérifiant en une seule requête GraphQL les 20 dépôts ayant eu un push récent, avec lien direct vers les logs d'échec.
- **Actualisation sobre et forçage manuel** : fréquence réglable (`15 min`, `30 min`, `1 h`, `3 h`, `6 h` ou `Manuel`), pause automatique écran éteint / verrouillé / veille, et bouton d'actualisation immédiate en haut du tiroir.
- **Sécurité des identifiants** : token personnel stocké exclusivement dans le Trousseau macOS, ou lecture en mémoire de ta session `gh auth token`. Aucun token n'est jamais écrit en clair ni journalisé.
- **Barre d'icônes évolutive** : architecture modulaire par connecteur avec badges iOS, centrée sur GitHub en v1 et prête pour d'autres sources (Reddit, RSS, etc.).
- **Intégration native** : icône optionnelle dans la barre des menus, lancement au démarrage (`SMAppService`), interface complète français et anglais, et zéro permission Accessibilité ou Enregistrement d'écran requise.

### Installation (macOS 14+)

1. Téléchargez `Nook-x.y.z-macos-arm64.dmg` (ou `.zip`) depuis la page [Releases](https://github.com/infinition/nook/releases).
2. Glissez `Nook.app` dans `/Applications`.
3. L'application open source étant signée en ad-hoc sans certificat Apple Developer payant, retirez l'attribut de quarantaine macOS une seule fois dans le Terminal :
   ```bash
   xattr -cr /Applications/Nook.app
   ```
4. Lancez `Nook.app`. Si `gh` CLI est déjà connecté, Nook se synchronise automatiquement ; sinon collez un Personal Access Token dans les Réglages (stocké dans le Trousseau macOS).

Conseil : désactivez Note rapide dans **Réglages Système > Bureau et Dock > Coins actifs** sur le coin inférieur droit pour éviter tout chevauchement.

### Compiler depuis les sources

```bash
git clone https://github.com/infinition/nook.git
cd nook
swift test
./scripts/build_app.sh --install
open /Applications/Nook.app
```

### Mention légale

Nook est un projet open source indépendant sous [licence MIT](LICENSE). Il n'est ni affilié, ni approuvé, ni sponsorisé par Apple Inc. ou GitHub, Inc. macOS est une marque déposée d'Apple Inc. ; GitHub est une marque déposée de GitHub, Inc.
