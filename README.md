<div align="center">

<img src="docs/icon.png" width="128" alt="Mac Volume Mixer">

# Mac Volume Mixer

**A volume slider for every app on your Mac, and a way to send each one to a different output.**

macOS gives you exactly one volume. Mac Volume Mixer gives you one per app — the Volume Mixer that Windows has and the Mac never got.

</div>

---

## What it does

- **Per-app volume.** Turn Spotify down without touching Discord. Every running app gets its own slider.
- **Per-app output routing.** Send Discord to your headphones while music keeps playing through your speakers. macOS has no built-in way to do this.
- **Auto-duck during calls.** Music drops automatically while an app that is holding the microphone is actually making sound, and comes back when it stops. Because it keys off real microphone use rather than a hardcoded list, it covers browser calls (Meet, Teams web) too.
- **Mute and solo.** Click an icon to mute; solo silences everything else.
- **Profiles.** Save a whole set of levels ("Gaming", "Meeting") and switch between them.
- **Global hotkey.** ⌥⌘B slides the panel in from the edge of the screen. Configurable.
- **Scroll to adjust.** Scroll over the menu bar icon to change the frontmost app's volume without opening anything.
- **Native look.** The panel is built on the system's own Liquid Glass material, with the same thin slider track as the macOS volume HUD. Optional "Monochrome icons" setting renders app icons as white silhouettes if you want the panel completely colourless.

Volumes, mutes and routing are remembered per app across restarts.

The panel floats above every other window, and closes again when you click back into your work, or on Escape or the hotkey. Turn off "Hide when clicking away" in Settings to keep it open instead.

## Requirements

- macOS 26 or later (the panel uses the system's native Liquid Glass material, `NSGlassEffectView`)
- Apple silicon or Intel

## Install

Download the latest `Mac Volume Mixer.app` from [Releases](../../releases) and drag it to `/Applications`.

The app is not signed with an Apple Developer ID, so macOS will refuse to open it and claim it "is damaged". It isn't. That is what Gatekeeper says about any app downloaded without a paid signing certificate. Clear the quarantine flag once:

```sh
xattr -d com.apple.quarantine "/Applications/Mac Volume Mixer.app"
```

Then open it normally. (If you'd rather not run that, you can [build from source](#building-from-source) instead.)

Mac Volume Mixer lives in the menu bar. It has no Dock icon and no main window. Press **⌥⌘B** or click the menu bar icon to open the mixer.

### Granting audio permission

The first time an app plays audio, macOS asks for permission to record system audio. **The app needs this to work at all**: it is how it reads each program's audio in order to control it.

The permission lives under **System Settings → Privacy & Security → Screen & System Audio Recording** — *not* under Microphone, which is the intuitive guess and does nothing here. The in-app "Open Settings" button takes you straight to the right pane.

If you dismiss or deny the prompt, you'll get a "can't hear your apps" screen. macOS does not report a denied permission as an error; it silently hands the app digital silence forever, which is why the app has to detect it and tell you. Grant the permission, then quit and reopen the app.

Mac Volume Mixer never records, stores, or transmits any audio. Captured audio is replayed to your speakers immediately and discarded.

## Updates

The app checks GitHub Releases on launch and once a day. When a newer version exists, the menu bar icon picks up a badge and an "Update to x.y" item appears in the menu, linking to the release.

It deliberately does not install updates for you. The app is not signed with an Apple Developer ID, and macOS ties privacy permissions to the signing identity, so replacing the app in place would drop your audio-capture grant and the app would go silent with no explanation. Updating by hand keeps you in the loop for the permission prompt that follows.

## How it works

It uses the Core Audio **process tap** API:

1. It creates a tap on each app's audio process and a private aggregate device to read it.
2. The tap is set to `mutedWhenTapped`, so the app's original output is silenced at the source.
3. It replays the captured audio through its own `AVAudioEngine`, applying your volume, so the slider changes what you actually hear.

Each app gets its own engine, which is what makes per-app output routing possible.

Three details that are easy to get wrong, in case you're building something similar:

- **Chromium and Electron apps** (Chrome, Spotify, Discord, Slack) render audio from a helper subprocess. The parent process still registers as an audio client, so tapping it alone yields a perfectly valid, permanently silent tap. The fix is to tap every process under a bundle ID and let the tap mix them down.
- **`NSAudioCaptureUsageDescription` must be in a real `Info.plist`.** Xcode's `INFOPLIST_KEY_*` build settings only support a fixed list of known keys and will silently drop this one. Without it, macOS never prompts and feeds you silence.
- **Process taps are gated by Screen & System Audio Recording, not Microphone.** Deep-linking a "fix this" button to the Microphone pane sends users somewhere that cannot possibly help.

## Building from source

```sh
git clone https://github.com/fabburst/mac-volume-mixer.git
cd mac-volume-mixer
open MacVolumeMixer.xcodeproj
```

Build and run the `MacVolumeMixer` scheme. No dependencies.

To build a release that runs on both Intel and Apple silicon, pass an explicit
destination. A plain `xcodebuild build` only produces a slice for the machine you
are on, which is how an Apple silicon Mac quietly ships an arm64-only app:

```sh
xcodebuild -project MacVolumeMixer.xcodeproj -scheme MacVolumeMixer -configuration Release \
  -destination 'generic/platform=macOS' build
```

Check the result with `lipo -archs`; it should print `x86_64 arm64`.

Note that the app **cannot be sandboxed**: process taps are unavailable inside the App Sandbox, which also means it can't ship on the Mac App Store.

### Keeping the audio permission across rebuilds

macOS ties the audio-capture grant to the signing identity. Ad-hoc signing (`codesign --sign -`, which is what Xcode does by default without a team) produces a new identity on every build, so the permission silently resets and the app goes quiet with no error. Create one self-signed **Code Signing** certificate in Keychain Access and point the project at it:

```
CODE_SIGN_IDENTITY = "Your Local Dev"
CODE_SIGN_STYLE = Manual
```

Grant the permission once after that and it survives every subsequent rebuild.

The app icon is generated rather than hand-drawn — see [`docs/makeicon.swift`](docs/makeicon.swift):

```sh
swift docs/makeicon.swift MacVolumeMixer/Assets.xcassets/AppIcon.appiconset
```

## Contributing

Issues and pull requests are welcome. Useful things to know:

- `ProcessTap.swift`: capture, mute and replay for a single app
- `ProcessAudioMixer.swift`: app discovery, volume pipeline (mute × solo × duck), ducking
- `AudioDevices.swift`: Core Audio property wrappers and output device enumeration
- `ContentView.swift`: the panel; the thin track is the drag target, not the whole row
- `GlassEffectView.swift`: the `NSGlassEffectView` bridge into SwiftUI
- `AppDelegate.swift`: floating panel, menu bar, hotkey, settings window

## Credits

A fork of [thewimpykid/faderonmac](https://github.com/thewimpykid/faderonmac) (originally *Fader*), rebuilt around the system's native design language.

## License

MIT. See [LICENSE](LICENSE).

---

# Mac Volume Mixer (français)

**Un curseur de volume pour chaque app de votre Mac, et de quoi envoyer chacune vers une sortie différente.**

macOS ne propose qu'un seul volume. Mac Volume Mixer en donne un par app — le Volume Mixer que Windows a et que le Mac n'a jamais eu.

## Ce que ça fait

- **Volume par app.** Baissez Spotify sans toucher à Discord. Chaque app en cours d'exécution a son propre curseur.
- **Routage de sortie par app.** Envoyez Discord vers votre casque pendant que la musique continue sur vos enceintes. macOS ne sait pas faire ça nativement.
- **Atténuation automatique pendant les appels.** La musique baisse dès qu'une app qui tient le micro produit réellement du son, et remonte quand elle s'arrête. Comme le déclencheur est l'usage réel du micro et non une liste figée d'apps, les appels dans le navigateur (Meet, Teams web) sont couverts aussi.
- **Sourdine et solo.** Cliquez sur une icône pour couper le son ; le solo fait taire tout le reste.
- **Profils.** Enregistrez un jeu de niveaux complet (« Jeu », « Réunion ») et basculez de l'un à l'autre.
- **Raccourci global.** ⌥⌘B fait glisser le panneau depuis le bord de l'écran. Configurable.
- **Molette pour ajuster.** Faites défiler au-dessus de l'icône de la barre des menus pour changer le volume de l'app au premier plan sans rien ouvrir.
- **Aspect natif.** Le panneau s'appuie sur le matériau Liquid Glass du système, avec la même piste fine que le réglage de volume de macOS. L'option « Monochrome icons » affiche les icônes d'app en silhouettes blanches si vous voulez un panneau totalement sans couleur.

Volumes, sourdines et routage sont mémorisés par app d'un lancement à l'autre.

Le panneau flotte au-dessus de toutes les autres fenêtres et se referme quand vous revenez à votre travail, avec Échap ou avec le raccourci. Désactivez « Hide when clicking away » dans les réglages pour le garder ouvert.

## Prérequis

- macOS 26 ou ultérieur (le panneau utilise le matériau Liquid Glass natif, `NSGlassEffectView`)
- Apple silicon ou Intel

## Installation

Téléchargez le dernier `Mac Volume Mixer.app` depuis les [Releases](../../releases) et glissez-le dans `/Applications`.

L'app n'est pas signée avec un identifiant Apple Developer : macOS refusera donc de l'ouvrir en affirmant qu'elle « est endommagée ». Elle ne l'est pas. C'est ce que Gatekeeper dit de toute app téléchargée sans certificat de signature payant. Retirez l'attribut de quarantaine une fois :

```sh
xattr -d com.apple.quarantine "/Applications/Mac Volume Mixer.app"
```

Ouvrez-la ensuite normalement. (Si vous préférez éviter cette commande, vous pouvez [compiler depuis les sources](#compiler-depuis-les-sources).)

Mac Volume Mixer vit dans la barre des menus. Pas d'icône dans le Dock, pas de fenêtre principale. Appuyez sur **⌥⌘B** ou cliquez sur l'icône de la barre des menus pour ouvrir le mixeur.

### Accorder la permission audio

À la première lecture de son par une app, macOS demande l'autorisation d'enregistrer l'audio du système. **L'app en a absolument besoin** : c'est ainsi qu'elle lit l'audio de chaque programme pour pouvoir le contrôler.

Cette permission se trouve dans **Réglages Système → Confidentialité et sécurité → Enregistrement de l'écran et des sons du système** — et *non* dans Microphone, qui est la supposition intuitive mais ne sert à rien ici. Le bouton « Open Settings » de l'app vous emmène directement au bon panneau.

Si vous refusez ou ignorez la demande, un écran « can't hear your apps » s'affiche. macOS ne signale pas une permission refusée comme une erreur : il fournit silencieusement du silence numérique à l'infini, d'où la nécessité pour l'app de le détecter et de vous prévenir. Accordez la permission, puis quittez et rouvrez l'app.

Mac Volume Mixer n'enregistre, ne stocke et ne transmet aucun son. L'audio capté est immédiatement rejoué vers vos haut-parleurs puis jeté.

## Mises à jour

L'app consulte les GitHub Releases au lancement puis une fois par jour. Quand une version plus récente existe, l'icône de la barre des menus reçoit une pastille et un élément « Update to x.y » apparaît dans le menu, avec un lien vers la release.

Elle n'installe délibérément pas les mises à jour à votre place. L'app n'est pas signée avec un identifiant Apple Developer, et macOS lie les permissions de confidentialité à l'identité de signature : remplacer l'app sur place supprimerait votre autorisation de capture audio et l'app deviendrait muette sans explication. Mettre à jour à la main vous garde dans la boucle pour la demande de permission qui suit.

## Comment ça marche

L'app utilise l'API Core Audio **process tap** :

1. Elle crée un tap sur le processus audio de chaque app et un périphérique agrégé privé pour le lire.
2. Le tap est réglé sur `mutedWhenTapped`, ce qui coupe la sortie d'origine de l'app à la source.
3. Elle rejoue l'audio capté via son propre `AVAudioEngine` en appliquant votre volume : le curseur change donc réellement ce que vous entendez.

Chaque app a son propre moteur, et c'est ce qui rend possible le routage de sortie par app.

Trois détails faciles à rater, si vous construisez quelque chose de similaire :

- **Les apps Chromium et Electron** (Chrome, Spotify, Discord, Slack) produisent leur audio depuis un sous-processus auxiliaire. Le processus parent s'enregistre quand même comme client audio : le tapper seul donne donc un tap parfaitement valide et définitivement silencieux. La solution est de tapper tous les processus d'un même bundle ID et de laisser le tap les mixer.
- **`NSAudioCaptureUsageDescription` doit être dans un vrai `Info.plist`.** Les réglages `INFOPLIST_KEY_*` de Xcode ne gèrent qu'une liste fixe de clés connues et suppriment silencieusement celle-ci. Sans elle, macOS ne demande jamais rien et vous sert du silence.
- **Les process taps dépendent de « Enregistrement de l'écran et des sons du système », pas du Microphone.** Faire pointer un bouton « corriger ceci » vers le panneau Microphone envoie l'utilisateur là où rien ne peut l'aider.

## Compiler depuis les sources

```sh
git clone https://github.com/fabburst/mac-volume-mixer.git
cd mac-volume-mixer
open MacVolumeMixer.xcodeproj
```

Compilez et lancez le schéma `MacVolumeMixer`. Aucune dépendance.

Pour produire une version qui tourne à la fois sur Intel et Apple silicon, passez une
destination explicite. Un simple `xcodebuild build` ne produit que la tranche de la
machine courante — c'est ainsi qu'un Mac Apple silicon livre discrètement une app
arm64 uniquement :

```sh
xcodebuild -project MacVolumeMixer.xcodeproj -scheme MacVolumeMixer -configuration Release \
  -destination 'generic/platform=macOS' build
```

Vérifiez le résultat avec `lipo -archs` : il doit afficher `x86_64 arm64`.

À noter : l'app **ne peut pas être sandboxée**, les process taps étant indisponibles dans l'App Sandbox — ce qui l'empêche aussi d'être publiée sur le Mac App Store.

### Conserver la permission audio entre deux compilations

macOS lie l'autorisation de capture audio à l'identité de signature. La signature ad-hoc (`codesign --sign -`, ce que fait Xcode par défaut sans équipe) produit une nouvelle identité à chaque compilation : la permission est donc réinitialisée en silence et l'app devient muette sans erreur. Créez un certificat auto-signé **Signature de code** dans Trousseau d'accès et pointez le projet dessus :

```
CODE_SIGN_IDENTITY = "Votre Dev Local"
CODE_SIGN_STYLE = Manual
```

Accordez la permission une fois après ça et elle survivra à toutes les recompilations.

L'icône de l'app est générée plutôt que dessinée à la main — voir [`docs/makeicon.swift`](docs/makeicon.swift) :

```sh
swift docs/makeicon.swift MacVolumeMixer/Assets.xcassets/AppIcon.appiconset
```

## Contribuer

Les issues et pull requests sont bienvenues. Quelques repères utiles :

- `ProcessTap.swift` : capture, coupure et réémission pour une app
- `ProcessAudioMixer.swift` : découverte des apps, chaîne de volume (sourdine × solo × duck), atténuation
- `AudioDevices.swift` : enveloppes des propriétés Core Audio et énumération des sorties
- `ContentView.swift` : le panneau ; la piste fine est la zone de glissement, pas la ligne entière
- `GlassEffectView.swift` : le pont `NSGlassEffectView` vers SwiftUI
- `AppDelegate.swift` : panneau flottant, barre des menus, raccourci, fenêtre de réglages

## Crédits

Fork de [thewimpykid/faderonmac](https://github.com/thewimpykid/faderonmac) (à l'origine *Fader*), reconstruit autour du langage visuel natif du système.

## Licence

MIT. Voir [LICENSE](LICENSE).
