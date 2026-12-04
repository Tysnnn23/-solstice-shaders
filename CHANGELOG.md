# Changelog

Format : une section par version, la plus récente en haut.

## [0.5.0] — Phase 5 : eau et reflets
- Vagues procédurales à crêtes fines (plusieurs couches, dispersion réaliste), détail réduit au loin pour éviter le scintillement.
- Eau physique : réfraction selon la profondeur, absorption (le rouge disparaît en premier), diffusion bleu-vert dans le volume, teinte du biome réglable.
- Reflets : réflexions en espace écran (SSR) avec repli sur le ciel, Fresnel, reflet du soleil et de la lune sur les vagues.
- Caustiques au fond de l'eau, calculées à partir des mêmes vagues (effet de lentille), atténuées avec la profondeur.
- Vue sous l'eau : absorption et diffusion entre l'œil et le décor, lueur vers le soleil, fenêtre de Snell et réflexion totale sous la surface ; brouillards de lave et de neige poudreuse.
- Pluie : blocs mouillés plus sombres et brillants, flaques sur le sol plat exposé au ciel (biomes pluvieux seulement), gouttes en ronds sur l'eau et les flaques.
- SSR des surfaces lisses (métaux, pierre polie, gemmes, glace, flaques) en Haute, toutes surfaces lisses en Ultra.
- Lumière directe du soleil plus faible sous la pluie.
- Profils : SSR ciel seul / eau / eau + blocs brillants / toutes surfaces, vagues 3/4/6/8 couches, caustiques à partir de Moyen.

## [0.4.0] — Phase 4 : lumières réalistes
- Table des émetteurs : chaque source a sa température de couleur réelle (torche 1900 K, lanterne 2000 K, pierre lumineuse 3000 K, lanterne marine 7500 K...) ou sa teinte propre (feu des âmes, redstone, améthyste, obsidienne pleureuse, portails...).
- Lumières colorées (floodfill) : le passage d'ombre voxelise les blocs autour du joueur, un compute shader propage la couleur de chaque source bloc par bloc ; l'intensité reste celle de la lumière vanilla (pas de fuite à travers les murs).
- Lumière directionnelle des blocs : les faces tournées à l'opposé d'une source reçoivent moins de lumière, les normal maps réagissent aux torches.
- Scintillement léger des flammes (torches, feu, bougies, lanternes), limité aux zones éclairées par des flammes.
- Lumière tenue en main (les deux mains), colorée selon l'objet (`item.properties`).
- Culling « safe zone » d'Iris : les blocs proches restent voxelisés même derrière le joueur.
- Profils : lumières colorées off en Performance/Moyen, 64 blocs en Haute, 96 blocs en Ultra.

## [0.3.0] — Phase 3 : godrays, brouillard volumétrique, TAA
- Lumière volumétrique raymarchée dans l'espace de la carte d'ombres (rayons découpés par les feuilles), demi-résolution, pas jitterés, suréchantillonnage bilatéral.
- Milieu physique : brume d'altitude + brume matinale au sol, plus dense par temps de pluie et dans les biomes humides (`humiditySmooth`, lissé).
- Phase de Henyey-Greenstein à deux lobes : rayons surtout visibles face au soleil.
- Godrays écran légers en repli (profil Performance).
- TAA : reprojection caméra, historique Catmull-Rom, clipping de variance en YCoCg, domaine tonemappé anti-ghosting ; netteté adaptative.
- Adaptation de l'œil : exposition automatique (log-moyenne pondérée au centre), plus rapide vers la lumière que vers l'obscurité.
- Profils : volumétrique off/8/12/20 pas.

## [0.2.0] — Phase 2 : ombres et lumière du soleil
- Carte d'ombres distordue (résolution concentrée autour du joueur, profondeur étendue ×5 pour les reliefs lointains).
- Ombres douces PCSS (nettes au contact, floues au loin) ou PCF, filtrage matériel quand Iris le permet.
- Ombres colorées à travers vitraux et verre teinté ; absorption de l'eau selon la profondeur.
- Diffusion sous-surface des feuilles, de l'herbe et de la neige (contre-jour), épaisseur lue dans la carte d'ombres.
- Occlusion ambiante GTAO en demi-résolution avec suréchantillonnage guidé par la profondeur, multi-rebond.
- Ciel sous l'horizon remplacé par la brume (plus de bande brune au bord du rendu), effet Purkinje la nuit.
- Lumière des blocs plus proche de l'inverse du carré.
- Profils : ombres 1024/2048/2048/4096, distance 96/128/160/224, AO off/rapide/GTAO/GTAO haute.

## [0.1.0] — Phase 1 : fondations
- Pipeline Iris complet pour Overworld, Nether et End (`world0`, `world-1`, `world1`), programmes générés par `tools/gen_programs.py`.
- G-buffer compact (albédo, matériau, lightmap, AO, normales, PBR) et éclairage différé en HDR linéaire.
- Ciel physique (Rayleigh, Mie, ozone) calculé une fois par frame dans une LUT 256×128, irradiance du ciel en harmoniques sphériques.
- Soleil avec assombrissement du limbe, lune avec phases, étoiles colorées qui scintillent.
- Brouillard atmosphérique en hauteur et brouillard de bord de rendu.
- Tonemap AgX (3 looks) ou ACES, balance des blancs, saturation, contraste, vignette, dithering.
- Menu d'options FR/EN, 4 profils (Performance, Moyen, Haute, Ultra), `block.properties` avec les blocs 26.x.
- Outils : `tools/validate.py` (compilation glslang par profil + liaison OpenGL optionnelle), `tools/package.py`, banc de prévisualisation hors-jeu `tools/preview/`.
