# Solstice Shaders

<p align="center"><img src="assets/logo/solstice-logo-stacked.png" alt="Solstice" width="320"></p>

Shader pack réaliste pour **Minecraft Java 26.2**, chargé par **Iris 1.11+** (Sodium requis), rendu OpenGL.
Inspiré de Photon, Complementary Unbound et Chocapic13, mais écrit de zéro (voir `CREDITS.md`).

## Ce que fait le pack
- **Ciel physique** : diffusion Rayleigh/Mie/ozone, couchers de soleil naturels, lune selon ses phases, étoiles.
- **Nuit réaliste** : ciel bleu marine, étoiles fines qui scintillent, lune nette avec halo, nuits sans lune vraiment sombres, vision de nuit de l'œil (couleurs pâles et bleutées, ombres de lune lisibles).
- **Ombres réalistes** : pénombre à la taille réelle du soleil (nette au pied, douce au loin), ombre des feuillages, ombres et rayons de lumière colorés à travers le verre, transmission dans les feuilles.
- **Soleil dans les pièces** : la tache de soleil d'une fenêtre éclaire toute la pièce et prend la couleur des murs et du sol, l'œil s'adapte à l'intérieur, rayons de soleil lumineux dans la poussière (plus forts quand le soleil est bas ou l'air humide), second rayon renvoyé par un sol brillant ; les reflets sous un toit montrent la pièce, pas le ciel ; la fenêtre vue de l'intérieur reste lisible (exposition locale).
- **Volumétrique** : godrays à travers les feuilles, brume matinale, brouillard plus dense sous la pluie.
- **Grottes sombres** : l'œil ne s'adapte pas au point de rendre une grotte claire comme le jour ; les torches y font des flaques de lumière douces.
- **Lumières réalistes** : couleur réelle de chaque source (torche, lanterne, feu des âmes...), lumières colorées qui se mélangent, scintillement des flammes, lumière tenue en main, adaptation de l'œil ; la lumière des blocs ne traverse pas les murs, mais passe par les trous des portes et trappes ajourées ; flaques de lumière qui retombent vite autour de chaque lampe, ombres douces des lampes, halos dans la pluie et la brume, couleurs qui déteignent d'une surface à l'autre.
- **Eau** : houle douce aux reflets cassés, eau profonde sombre, réfraction, absorption, caustiques, reflets (SSR), vue sous l'eau profonde (bleu saturé, caustiques au fond, rayons depuis la surface, fenêtre de Snell), couleur selon le biome, vagues naturelles, flaques et surfaces mouillées, ronds et gouttelettes qui rebondissent sous la pluie, reflets dansants du soleil sur les murs et sous les ponts, cascades translucides et ruisseaux qui suivent le courant avec de l'écume douce.
- **Nuages** : cumulus volumétriques réalistes (types variés, bases plates, sommets en chou-fleur, bords effilochés), sombres et éclairés par la lune la nuit, cirrus, ombres des nuages, couche grise sous la pluie, éclairs fins et ramifiés qui éclairent le paysage et les nuages, ciel différent chaque jour.
- **Matières** : relief et brillance tirés des textures du jeu (aucun pack de ressources requis), ou packs LabPBR (normal maps, relief POM).
- **Terrain lointain** : compatible Distant Horizons et Voxy, avec éclairage, brume, eau et ombres du relief.
- **Nether** : brume profonde en bancs teintée selon le biome, lave qui éclaire plafonds et parois, croûte de lave qui dérive avec fissures incandescentes, étincelles et cendre, air chaud qui ondule.
- **End** : planète géante à anneaux (ombres des anneaux, division de Cassini, petite lune), ciel profond avec nébuleuse et bandes de poussière, brume violette sur le vide, flashs de l'End.
- **Menu** : réglages rangés par catégories, écran de réglages rapides, textes en français pour les jeux en français (France, Canada, Suisse) et en anglais pour les autres langues.
- **Post-process** : TAA, bloom physique, reflets d'objectif (optionnels), tonemap AgX ou ACES, étalonnage.

## Installation
1. Installe **Iris 1.11+** (avec Sodium) pour Minecraft 26.2.
2. Télécharge `dist/Solstice-26.2-IRIS.zip` et mets-le **sans le dézipper** dans `.minecraft/shaderpacks/`.
3. En jeu : Options → Vidéo → Packs de shaders → **Solstice**.
4. Choisis un profil en haut du menu du pack : **Performance**, **Moyen**, **Haute** ou **Ultra**.

## Profils
| Effet | Performance | Moyen | Haute | Ultra |
|---|---|---|---|---|
| Carte d'ombres | 1024, PCF | 2048, PCF | 2048, réaliste | 4096, réaliste |
| Godrays / brume volumétrique | godrays écran | 8 pas | 12 pas | 20 pas |
| Lumières colorées | non | non | 64 blocs | 96 blocs |
| Nuages | plats | réalistes ¼ rés. | réalistes ½ rés. | réalistes ½ rés., plus de pas |
| Relief des vagues | non | non | 8 pas | 12 pas |
| Ombres pendant les éclairs | non | oui | oui | oui, plus de détail |
| Occlusion ambiante | non | SSAO | GTAO | GTAO+ |
| Soleil dans les pièces | lumière de la pièce | + rebond du soleil (8) | + rebond (12), toits en voxels | path tracing |
| Reflets SSR | ciel seul | eau | eau + surfaces brillantes | toutes surfaces |
| Bloom | léger | oui | oui | oui + reflets d'objectif |
| Couleurs qui déteignent | non | non | GI en espace écran | path tracing |
| Ombres des lampes | non | non | oui (une lampe par pixel et image) | oui (path tracing) |
| Rayons réfléchis, halos volumétriques, reflets dansants | non | non | oui | oui |

Les profils ne visent pas une carte graphique précise : Performance pour les machines modestes, Moyen et Haute pour les cartes de milieu de gamme, Ultra (path tracing) pour le haut de gamme. Aucun chiffre de FPS n'est annoncé tant qu'il n'a pas été mesuré en jeu. Chaque effet reste réglable à la main dans les écrans du menu.

## Monde de test
`dist/SolsticeTestWorld-datapack.zip` construit un terrain d'essai pour le shader (Minecraft 26.2) :
1. Crée un monde **Plat** (préréglage « Classique »), **commandes activées**, mode Créatif.
2. Avant de le créer : **Packs de données** → glisse le zip dans la fenêtre → passe-le à droite (« Sélectionnés »).
3. En jeu : `/function solstice:construire` (environ 20 s), puis `/function solstice:menu`.

Le menu donne des boutons cliquables pour aller à chaque zone, changer l'heure (de l'aube à minuit, ou la figer) et la météo (pluie, orage). Zones : maison à lampes (fuite de lumière), maison ouverte, maison à porte en chêne (lumière par les trous), salon éclairé par ses vitres (soleil du matin et du soir), galerie des reflets (sol poli, métaux), boîte de Cornell et pièce éclairée par un trou (path tracing), tunnel de 22 lumières colorées, cubes de verre, salle des vitraux (godrays colorés), murs de verre, matériaux, 6 lacs de biomes différents, mer avec ponton, laboratoire d'ombres, forêt, grotte souterraine avec puits de lumière.

## Développement
- `python3 tools/logo/make_logo.py` : régénère le logo (`assets/logo/`, SVG et PNG).
- `python3 tools/validate.py` : compile chaque programme pour chaque profil (glslang), vérifie le menu, les traductions et les buffers. `--gl` compile aussi avec le pilote OpenGL.
- `python3 tools/gen_programs.py` : régénère les fichiers fins `world*/` à partir de `shaders/lib/programs/`.
- `python3 tools/gen_noise.py` : régénère la texture de bruit 3D des nuages.
- `python3 tools/package.py` : construit `dist/Solstice-26.2-IRIS.zip`, sans les commentaires du code (`tools/strip_comments.py` ; `--keep-comments` pour les garder). Le zip sans commentaires se vérifie avec `validate.py --stripped`.
- `python3 tools/testworld/gen_testworld.py` : régénère le pack de données du monde de test.
- `tools/preview/` : banc de rendu hors jeu (scènes de test simplifiées, aucune valeur de FPS représentative).

Les règles du projet sont dans `CLAUDE.md`, les skills dans `.claude/skills/`.

## Licence
Licence personnelle, tous droits réservés : voir `LICENSE`. En résumé :
- autorisé : jouer avec, faire des captures, vidéos et streams (même monétisés), le modifier pour soi, l'inclure non modifié dans un modpack qui le télécharge depuis sa page officielle ;
- interdit sans permission écrite : le republier (modifié ou non), publier une version modifiée, reprendre son code ou son logo, le vendre, se l'attribuer.
