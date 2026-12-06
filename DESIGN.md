# DESIGN.md — Ouispr

Référence design unique de Ouispr, écrite le 6 déc. 2026 pour la **version desktop (Mac)**.
Elle rassemble les décisions d'Alex prises dans les fils design du projet Claude, les bancs
d'essai et le code SwiftUI réellement livré (1.4, build 85).

> **Où est le code de référence.** `main` ne contient PAS le design actuel : la PR 17 (design
> V2) n'a jamais été fusionnée. Le design livré sur l'iPhone d'Alex vit sur la branche
> `claude/project-thread-1fxchx` (commit `1f03aa1`, 1.4 build 85), qui contient
> `claude/project-thread-kb5ooj` (PR 17). Les chemins de fichiers ci-dessous renvoient à
> cette branche :
>
> ```bash
> git fetch origin claude/project-thread-1fxchx
> git show origin/claude/project-thread-1fxchx:OuisprCore/Sources/OuisprCore/Design/OuisprColors.swift
> ```

Quand une décision et le code divergent, c'est signalé dans **§ 12 Écarts**.

---

## 1. Principes (non négociables)

1. **Sobre, minimaliste, épuré, très haut de gamme.** En cas de doute, la variante la plus
   discrète. Après la Beta 47 (« trop d'effets »), Alex a tranché : **on garde le personnage,
   tout le reste est sobre**.
2. **Fluidité d'abord.** Aucune fonction ne doit ajouter saccade ou bug (règle permanente,
   2 déc. 2026). Viser 60 i/s minimum, 120 Hz sur écran ProMotion.
3. **Le texte apparaît par flou, mot à mot** (du flou au net). Règle permanente : toujours
   conservée, partout où un texte dicté apparaît.
4. **Clair d'abord**, sombre dérivé (gris anthracite, pas noir).
5. **Encre** : pictogrammes nus à l'encre, sans disque, sans ombre, sans contour.
6. **Verre (Liquid Glass) réservé aux commandes**. Les cartes et listes sont plates.
7. **Vouvoiement** dans toute l'interface française.
8. **Best in class sourcé** + **banc jouable** pour tout choix de ressenti à plusieurs options
   (animation, durée, courbe, couleur, densité), avant de coder.
9. **Contrôle avant livraison** : clair/sombre, grand texte (Dynamic Type), Réduire les
   animations, cibles ≥ 44 pt, contraste texte ≥ 4,5:1.

---

## 2. Couleurs

Source : `OuisprCore/Sources/OuisprCore/Design/OuisprColors.swift`.

| Jeton (Swift) | Clair | Sombre | Usage |
|---|---|---|---|
| `ouisprBackground` | `#F7F8FA` | `#1C1D21` | Fond des écrans |
| `ouisprSurface` | `#FFFFFF` | `#26272C` | Cartes, listes plates |
| `ouisprTextPrimary` | `#14161B` | `#EDEFF3` | Texte principal |
| `ouisprTextSecondary` | `#4A4F5A` | `#A8AFBD` | Sous-titres, libellés d'étape |
| `ouisprTextTertiary` | `#666C78` | `#8A91A0` | Indices, heures (≥ 4,5:1) |
| `ouisprInk` | `#14161B` | `#F4F6FB` | Trait du personnage, pictos, bouton micro |
| `ouisprAccent` | `#2756D6` | `#3D7EFF` | Accent en **remplissage** (blanc dessus) |
| `ouisprAccentText` | `#2756D6` | `#6BA3FF` | Accent en **texte / glyphe** (liens, « Tout voir ») |
| `ouisprRecording` | `#EF4444` | idem | Rouge d'enregistrement (quasi plus utilisé) |
| `ouisprSuccess` | `#22C55E` | idem | Succès |

Pourquoi deux accents : `#3D7EFF` en texte sur `#F7F8FA` = 3,7:1 et sur `#26272C` = 3,99:1,
sous les 4,5:1 WCAG. `#2756D6` passe en clair (5,8:1), `#6BA3FF` en sombre (5,9:1).

**Fond** (`OuisprBackdrop.swift`) : dégradé **fixe** très léger (« voile léger », choix Alex
27 nov.) = `#3D7EFF` à 6 % en haut, 2,7 % à 38 %, 0 % à 70 % de la hauteur, posé sur
`ouisprBackground`. Il ne bouge jamais. La brume animée est abandonnée.

**Dégradé de marque** `#2F6BFF → #7C5CFF` (`OuisprSphereGradient`) : décidé pour la sphère et
le bouton principal (V2), aujourd'hui **sans usage** (voir § 12).

---

## 3. Typographie

Source : `OuisprTypography.swift`. SF Pro (système), styles Dynamic Type, jamais de taille figée
sauf exception signalée.

| Jeton | Style | Taille par défaut |
|---|---|---|
| `ouisprHeading` | `.title` semi-gras | 28 pt |
| `ouisprSubheading` | `.title3` semi-gras | 20 pt |
| `ouisprBody` | `.body` | 17 pt |
| `ouisprCaption` | `.caption` | 12 pt |
| `ouisprDictation` | `.title` regular | 28 pt, texte dicté, aligné à gauche, interligne 34 pt |
| `ouisprStageLabel` | `.subheadline` | 15 pt |

- Titres d'écran : titres **natifs 34 pt gras** (large title iOS).
- SF Pro droit, **pas** SF Rounded (jugé « sympa mais pas sobre »).
- Mots d'état de la dictée (« Écoute », « Mise au propre », « Terminé ») : style « murmure »,
  **13 pt, encre 45 % (secondaire 32 %)**, sans pastille, « Terminé » s'efface en 1,5 s.

---

## 4. Matières, grille, formes

- **Grille 8 pt**, lignes de base alignées, marges système.
- **Verre** : `.glassEffect(.regular)` (iOS 26 / macOS 26), repli `.regularMaterial`
  (`GlassModifier.swift`). Uniquement sur les commandes (bouton, tuile du mode). Jamais sur
  les cartes. Le cumul de verres a fait tomber l'accueil à 29 i/s sur iPhone : à surveiller.
- **Cartes / listes** : plates, `ouisprSurface`, coins continus **24 pt** (liste des récentes).
- **Appui** (`GlassPressStyle`) : échelle 0,97, opacité 0,85, ease-out 0,15 s, sans rebond.
- **Cibles tactiles** : 44 × 44 pt minimum partout.

---

## 5. Mouvement

Source : `Motion.swift`. Une seule échelle pour toutes les animations ponctuelles :

| Nom | Valeur | Usage |
|---|---|---|
| `Motion.quick` | 0,15 s | Retour d'appui, petit élément qui entre/sort |
| `Motion.standard` | 0,25 s | Contenu qui change sur place, fondu entre deux états |
| `Motion.emphasized` | 0,4 s | Changement à l'échelle d'un écran |
| `Motion.snappy` | ressort 0,3 s, rebond 0,15 | Interactif, interruptible (bascule, option choisie) |
| `Motion.gentle` | ressort 0,45 s, rebond 0,1 | Arrivée d'un écran ou d'une carte |

Règles :
- Ressorts au modèle Apple (WWDC23 « Animate with springs ») : durée + rebond, rebond < 0,4.
- **Réduire les animations** : pas de passages ni de boucles ; chaque état est montré figé et
  on passe de l'un à l'autre par un fondu (HIG Motion : alternative calme, pas rien).
- Rien d'autre que le personnage ne bouge sur l'accueil.
- Pause des animations quand la vue est cachée ou l'app en arrière-plan.

### Révélation du texte, mot à mot (`WordRevealPlan.swift`, `RevealingText.swift`)

- Départ après 0,1 s, un mot toutes les **0,11 s**, chaque mot passe du flou au net en
  **0,35 s** (flou de départ ~6 pt).
- Étalement maximal 2,5 s : un texte long accélère pour finir à temps.
- Au-delà de **150 mots** ou sous Réduire les animations : un seul fondu.
- Une vue par mot (mise en page « paragraphe » maison `WordFlowLayout`), gauche à droite.

---

## 6. Le personnage (« trait d'encre »)

Choisi sur les bancs du 23–24 nov. 2026, intégré Beta 45. Remplace la sphère de particules
(supprimée). Fichiers : `InkCharacterGeometry.swift`, `InkCharacterDriver.swift`,
`OuisprApp/Views/InkCharacter/InkCharacterView.swift`.

**Idée** : un **seul trait d'encre vivant** qui change de forme, sans fondu, sans flou, sans
coupure (principes Disney : arcs, anticipation, étirement, suites de mouvement).
**Pas d'ombre** (supprimée par Alex : inexistante en sombre). Une seule encre (`ouisprInk`).

| État | Forme |
|---|---|
| Repos | Deux yeux (capsules), regard qui flâne, clignements |
| Écoute | Onde du logo : 5 ondulations, les 3 du milieu aux hauteurs des barres du logo (18/42/27) et suivant la voix (35–170 %), crêtes qui glissent |
| Traitement | Une seule crête qui respire au centre (cycle **1,6 s**) |
| Terminé | Deux **yeux rieurs** (^ ^, demi-lunes arrondies) |

**Passages** (durées validées) :
- Repos → écoute : **arche, 0,9 s**. Les yeux se tassent, s'écartent, montent et se rejoignent
  en arche par le haut ; l'arche se pose en onde depuis le centre. Le trait réagit à la voix
  pendant l'arc.
- Écoute → traitement : **0,7 s**, l'onde s'éteint par les bords, reste une crête.
- Traitement → terminé : **goutte « nette », 0,8 s**. Le trait se tasse, s'étire, forme un col
  liquide qui se rompt ; chaque moitié revient et se courbe en œil rieur.
- Terminé → repos : **0,55 s**, chaque arc se referme puis se redresse en œil (petit « pop »).
- Annulation : passage joué à l'envers, 0,7 s. Ressort des yeux 0,32 s.
- Un passage commencé va toujours au bout (accéléré ×2,5 si l'état change en route).

**Tailles** (vue de référence 200 pt dans le cadre de 240 pt de l'accueil = banc +20 %) :
yeux ~22 pt de haut, onde ~128 pt de large, trait ~9,6 pt.
Le personnage reste **au même endroit** de l'accueil à l'écran de dictée (même instance, même
mouvement). Accueil au repos : 30 i/s suffisent ; en mouvement : pleine fréquence.

**Rendu** : `Canvas` dans un `TimelineView` (moins de 100 points par image, < 1 ms). Pas de
shader. Décoratif : masqué pour VoiceOver, l'étape est toujours écrite à côté.

---

## 7. Bouton micro et commandes

Source : `InkMicButton.swift`, `RecordingView.swift`.

- **Bouton micro** = « logo dans le bouton » (choix 25 nov.) : **disque d'encre plein de
  72 pt** (56 pt dans le clavier) portant les 3 barres du logo, immobiles.
  - Au toucher : les barres se tassent avec les yeux du personnage.
  - À l'écoute : les barres deviennent un **carré d'arrêt** (24 pt, coins 6 pt) dans le
    disque. Le disque ne rétrécit jamais.
  - Traitement : barres estompées, non cliquable.
  - **Sans anneau** autour (retiré par Alex).
- **Autres commandes** (✕, copier, partager, réessayer, réglages) : **pictogrammes nus** à
  l'encre 50 %, 20 pt, zone 44 × 44, de part et d'autre du bouton (≈ 88 pt du centre).
  Plus de ✓ (doublon du stop). Rangée des commandes à ~75 % de la hauteur de l'écran.
- Pas de flèches → ← autour du bouton (retirées). Appui long = choix du mode, sans indice.

---

## 8. Écrans de l'app

### Accueil (`HomeView.swift`) — écran unique
De haut en bas (« Banc Ouispr épuré », 27 nov.) :
1. Réglages : picto nu en haut à droite (20 pt semi-gras, 44 pt).
2. Le personnage.
3. Sous lui, **le nom du mode** de la prochaine dictée = le bouton qui le change : nom seul,
   gras, encre 50 %, petit chevron. Sur iOS 26 il s'étire **vers le haut en tuile de verre**
   (coins 26 pt) contenant les modes (Normal, modes épinglés, mode par défaut). Sinon, menu
   natif.
4. « Récentes » (titre 3 semi-gras) + « Tout voir » (accent texte) : **liste plate des
   3 dernières dictées**, immobile, sur fond `ouisprSurface`, coins 24 pt, séparateurs.
5. Le bouton micro.

Pas de barre d'onglets. L'historique et les réglages s'ouvrent en feuilles.

### Ligne de dictée (`DictationRow.swift`)
Texte sur **2 lignes** (body), heure ou date à droite de la première ligne (subheadline,
tertiaire). Hauteur min **72 pt** (12 + 2 × 24 + 12), grandit avec le texte. Rien d'autre.

### Historique (`HistoryView.swift`)
Feuille depuis « Tout voir » ou balayage vers le haut. Grand titre natif, sections
**Aujourd'hui / Hier / Cette semaine / Plus ancien**, mêmes lignes que l'accueil.
**Recherche en bas de l'écran** (portée du pouce, `.searchable`). Balayage pour supprimer,
appui long Copier/Supprimer. Moteur de recherche : étude
https://claude.ai/artifact/8GVjJEy1EmUtQ9TDcJonY7 (mots dans le désordre, pluriels, fautes,
surlignage, sens ; PR 29).

### Écran de dictée (`RecordingView.swift`)
Mise en page stable : libellé d'étape (murmure), personnage, texte, commandes ; rien ne saute.
Le texte dicté arrive mot à mot du flou au net, 28 pt, aligné à gauche ; un texte long défile
avec le haut en fondu.

### Modes et style
- **Nettoyage** : toujours actif.
- **Style global** (Réglages uniquement) : Formel / **Décontracté (défaut)** / Très décontracté.
- **Mode** (par dictée) : Rédigé, Liste, Traduire.

---

## 9. Clavier iOS (pour mémoire)

Hors périmètre desktop, mais il fixe des motifs réutilisables :
- Au plus près du clavier natif Apple (hauteur, ratios), ~50–60 Mo max.
- Barre du haut : ☰ et micro en **icônes pleines à l'encre**, sans disque ni verre
  (`InkBarsMicButton`). Le micro se transforme par morphing de traits (`InkMicMorph`) en ✓,
  ✕, puis yeux rieurs ◠ ◠ (épaisseurs ✓ 3,6 / ✕ 2,8 / ◠ 3,2).
- **Trois cases sur mot sélectionné** : à gauche « mot » entre guillemets (garder), au centre
  la correction en gras, à droite picto d'ajout + « Mémoriser » → « Mémorisé ✓ », tout à
  l'encre, aucun bleu. Capture : `ouispr/trois-cases/case-memoriser.png` (fichiers du projet).
- Jamais de correction proposée sur une URL.

---

## 10. Logo et marque

- Logo : 3 barres verticales en capsule, hauteurs **18 / 42 / 27**, largeur = 9/42 de la plus
  haute, écart 7,5/42 (`OuisprLogoGeometry.swift`, `assets/brand/appicon-*.svg`).
- Logo **à refaire en fin de projet** autour du « O » (+ personnage). Ne pas le retoucher avant.

---

## 11. Version desktop : points d'attention

- Tout le dossier `OuisprCore/.../Design/` est entouré de `#if os(iOS)` et passe par `UIColor`
  (couleurs adaptatives). Sur macOS, il faut un équivalent `NSColor(name:dynamicProvider:)`
  ou un catalogue d'assets ; les **valeurs** ci-dessus restent la référence.
- Le personnage (`InkCharacterGeometry`, `InkCharacterDriver`) est du calcul pur + `Canvas` :
  portable tel quel sur macOS.
- Référence d'ambiance Mac donnée par Alex au départ (« image 3 ») ; modèle fonctionnel cité :
  Handy. Même règles : clair d'abord, encre, verre sur les commandes seules, vouvoiement.
- Respecter Réduire les animations et le contraste accru de macOS comme sur iOS.

---

## 12. Écarts entre décisions et code (à connaître)

1. **`main` n'a pas le design** : il est sur `claude/project-thread-1fxchx` (PR 17 jamais
   fusionnée).
2. **Dégradé de marque `#2F6BFF → #7C5CFF`** : décidé en V2 pour la sphère et le bouton,
   mais la sphère est supprimée et le bouton est à l'encre. Le jeton n'est plus utilisé
   nulle part : à confirmer avec Alex s'il garde un rôle (desktop, logo final) ou s'il
   disparaît.
3. **Menu du mode** : décision du 26 nov. = menu natif ; remplacée le 29 nov. par la **tuile
   qui s'étire vers le haut** (code conforme à la dernière décision).
4. **Appui** : le commentaire dit 140 ms, le code utilise `Motion.quick` = 150 ms.
5. **Accent sombre** : la fiche dit `#3D7EFF` ; le code ajoute `#6BA3FF` pour le texte
   (contraste). Conforme à la correction V1.1, mais à savoir.
6. **Encre sombre** `#F4F6FB` ≠ texte sombre `#EDEFF3` (volontaire, banc du 24 nov.).
7. **`CLAUDE.md` et `assets/brand/ouispr-brand-kit.html` sont obsolètes** pour les couleurs
   (fond `#0A1628`, surface `#161C2C`, accent `#3D7EFF`) : c'est l'ancienne charte sombre
   Dictus. La référence est ce fichier.
8. **Brume vivante** : abandonnée au profit du voile fixe (`OuisprBackdrop`). Ne pas la
   confondre avec `OuisprHalo.swift`, qui n'est que l'emplacement de 92 pt autour du micro et
   l'anneau de verre de la pilule du clavier.

---

## 13. Sources

**Fils du projet Claude « Ouispr »** (non accessibles depuis le dépôt) :
- Refondre le design : `cmsg_017N5dayQ4BTuosRPeaHux8nNF1sfi3vu9dn7EvZbfeMDJ`
- Historique, structure, accueil : `cmsg_017N5dayQ4BTuosRPeaHux8n5ktVnqMwRwpSqY58XxhNk5`
- Audit Emil Kowalski (motion) : `cmsg_017N5dayQ4BTuosRPeaHux8nCkjT69bQ86TtnQDWk37CFg`
- Itérer sur le design sans installer : `cmsg_017N5dayQ4BTuosRPeaHux8nXV3RD3Js6ofsAHWwaNiCJ3`
- Handover « Règles du projet Ouispr V1.1 » : résumé au § 1.

**Artefacts (privés, compte d'Alex)** :
- Maquettes V1 : https://claude.ai/artifact/596MQbk4srrmxHwyQXQ8nu
- Direction irisée : https://claude.ai/artifact/AZuNwNfSJLQHUrC6cfPVGE
- Personnage (essai 3) : https://claude.ai/artifact/1CQn23jitXzGwg8a46x15v
- Trait vivant (transitions) : https://claude.ai/artifact/Dfa18jzx1syju2ueTjxKLn
- Yeux rieurs / goutte : https://claude.ai/artifact/RMX39CVWVAumM6NE8vFXQu
- Départ en arche : https://claude.ai/artifact/UYbaQm3HkMKpLt3Rv4RzkT
- Bouton micro : https://claude.ai/artifact/QRCgFJK4YqrJ82TAngAq3N
- Écran de dictée : https://claude.ai/artifact/Gnx7UjuKkrt52Qo3GssHYz
- Bouton mode V1.1 : https://claude.ai/artifact/3R8HQTSxscCc5LAc9r3tCp
- Fiche historique/accueil : https://claude.ai/artifact/5AtNaNxXRKgzc9r24H2hUp
- Banc épuré (version finale) : https://claude.ai/artifact/DuUWotU4BPXZEVR7CDqAzZ
- Recherche historique : https://claude.ai/artifact/8GVjJEy1EmUtQ9TDcJonY7
- Document : « Ouispr – Fiche de direction visuelle V2 » (Claude Docs).

**Fichiers du projet Claude** (`/mnt/project-files/ouispr/`) : `design/` (bancs 1 à 8,
recherche sphère), `structure/` (accueil, cartes, mode, Pro), `trois-cases/`.

**Code** (branche `claude/project-thread-1fxchx`) : `OuisprCore/Sources/OuisprCore/Design/`,
`OuisprApp/Views/` (HomeView, HomeModeMenu, HomeModeTile, HistoryView, DictationRow,
RecordingView, InkCharacter/).
