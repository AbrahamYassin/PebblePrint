<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-sombre.svg">
  <img alt="PebblePrint" src="docs/logo-clair.svg" width="420">
</picture>

**Design. Print. Simplify.**

[![Donate with PayPal](https://img.shields.io/badge/Donate%20with-PayPal-0070BA?logo=paypal&logoColor=white)](https://paypal.me/abraham14s)
[![License: MIT](https://img.shields.io/badge/License-MIT-1F5BFF.svg)](LICENSE)

Concevez et imprimez des cartes PVC avec l'Evolis Pebble, sur Mac Apple Silicon. Ce dépôt contient **l'application** et **le pilote d'impression**. Tout fonctionne hors connexion.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/captures/editeur-sombre.png">
  <img alt="Éditeur de PebblePrint avec une carte de visite, les outils à gauche et les propriétés à droite" src="docs/captures/editeur-clair.png">
</picture>

- Éditeur de cartes CR80 : textes, images, formes, calques, modèles, recto et verso
- QR code généré à partir d'un simple lien
- Impression directe, avec aperçu exact, et export PDF ou PNG
- Compteur de ruban et de cartes, avec alerte et coût estimé

## Captures d'écran

| QR code à partir d'un lien | Recto et verso |
|---|---|
| ![QR code sélectionné, avec son lien modifiable](docs/captures/qr-code.png) | ![Verso de la carte dans l'éditeur](docs/captures/verso.png) |

| Modèles | Impression, avec aperçu exact et coût |
|---|---|
| ![Modèles de cartes fournis](docs/captures/modeles.png) | ![Fenêtre d'impression](docs/captures/impression.png) |

| Compteur de ruban et de cartes | Installeur du pilote et de l'application |
|---|---|
| ![Réglages des consommables](docs/captures/consommables.png) | ![Installeur en deux étapes](docs/captures/installeur.png) |

## Installation

Il faut un Mac Apple Silicon (M1 ou plus récent) et macOS 14 ou plus récent. Testé sur un M1 Max avec macOS 26.1.

1. Téléchargez `PebblePrint.dmg` depuis la page **Releases** et ouvrez-le.
2. Branchez et allumez l'imprimante.
3. Ouvrez **Installer PebblePrint**, puis cliquez sur **Installer**. L'installeur ajoute le pilote (macOS demande le mot de passe administrateur), confirme sa réussite, puis installe l'application.

L'application n'est pas encore certifiée par Apple : macOS bloque le premier lancement. Si vous faites confiance à ce projet, ouvrez **Réglages Système > Confidentialité et sécurité**, puis cliquez sur **Ouvrir quand même**. macOS peut le demander une fois pour l'installeur et une fois pour l'application.

Aucune carte n'est imprimée pendant l'installation. Si l'imprimante n'était pas branchée, l'installeur propose de la configurer ensuite.

### Désinstallation

Mettez PebblePrint à la corbeille. Pour retirer aussi le pilote, dans le Terminal :

```sh
sudo lpadmin -x EVOLIS_Pebble
sudo rm /usr/libexec/cups/filter/rastertopebble
sudo rm "/Library/Printers/PPDs/Contents/Resources/Evolis-Pebble-Monochrome.ppd"
sudo pkgutil --forget org.evolis-pebble.driver
```

Vos cartes restent dans `~/Library/Application Support/NFC Card Studio/` (ancien nom du projet).

## Limites

- Un seul format : CR80, 1016 × 648 px à 300 dpi, sans réglage de qualité.
- Le verso est une seconde passe : il faut réinsérer la carte à la main.
- La puce NFC n'est pas programmée : l'application imprime seulement la carte.
- Le pilote ne signale ni la fin du ruban ni un bourrage. Le compteur est une estimation, et « Terminée » signifie que les données ont été transmises.
- En couleur, le noir est un mélange des encres cyan, magenta et jaune. Le mode « Noir seul » exige un ruban noir.
- Changer l'imprimante de port USB peut obliger à relancer l'installeur.
- Pilote expérimental, essayé sur une seule imprimante avec un ruban YMCKO.

## Compiler

Les Command Line Tools suffisent (`xcode-select --install`), Xcode n'est pas nécessaire.

```sh
scripts/build-app.sh                       # dist/PebblePrint.dmg et son contenu
scripts/swiftw.sh --product StudioCheck
.build/release/StudioCheck                 # tests sans carte ni ruban ; pilote installé requis
scripts/selftest.sh /tmp/pp                # test de l'interface
scripts/selftest-installer.sh /tmp/pp      # test de l'installeur, pilote simulé
scripts/selftest.sh /tmp/pp captures       # refait les captures d'écran, données fictives
```

| Dossier | Contenu |
|---|---|
| `Sources/StudioCore` | Modèle, rendu, stockage et impression |
| `Sources/NFCCardStudio` | Interface de l'application |
| `Sources/PebbleInstaller` | Installeur du pilote et de l'application |
| `Sources/BrandUI` | Logo, couleurs et panneaux communs |
| `driver` | [Pilote CUPS](driver/README.md) |

## Support

This application is free and open source. Your support helps keep this project alive.

[❤️ Support this project](https://paypal.me/abraham14s) — donations are optional; every feature stays free.

## Licence

[MIT](LICENSE) — Copyright © 2026 Yassin BRAHIM

Projet indépendant, non affilié à Evolis, Apple ou PayPal ; ces noms appartiennent à leurs propriétaires. Tracé du logo PayPal : Simple Icons (CC0).
