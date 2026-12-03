---
name: realistic-lighting
description: Choix techniques pour le rendu réaliste de Solstice (atmosphère, soleil, ombres douces, godrays à travers les feuilles, lumières réalistes et colorées, eau, nuages, post-process). À utiliser quand on implémente ou retouche un effet visuel.
---

# Éclairage réaliste de Solstice

Règle d'or : **tout calcul de lumière se fait en HDR linéaire**. La conversion sRGB et le tonemap n'ont lieu que dans `final`.

## Atmosphère et cycle jour/nuit
- Diffusion physique Rayleigh + Mie + absorption ozone, précalculée dans une petite LUT (transmittance + ciel) pour ne pas recalculer par pixel.
- Couleur et intensité du soleil dérivées de la transmittance : les couchers deviennent orange/rouge naturellement, sans couleurs codées en dur.
- Nuit : lune selon les phases, ciel étoilé, éclairage bleuté faible (effet Purkinje léger, désactivable).
- Météo : pluie et orage abaissent la lumière directe, épaississent le brouillard, mouillent les surfaces (rugosité réduite, flaques via bruit + lightmap ciel). Toutes les transitions sont lissées dans le temps (custom uniforms avec `smooth()`), jamais de saut brutal.

## Ombres
- Carte d'ombres distordue (plus de résolution près du joueur), filtrage PCSS : ombres nettes au contact, floues au loin.
- Ombres colorées à travers vitraux et eau via `shadowcolor0`.
- Subsurface scattering approximatif sur feuilles et herbe (lumière qui traverse les feuilles contre-jour).

## Godrays à travers les feuilles (priorité du joueur)
- Brouillard volumétrique raymarché **dans l'espace de la carte d'ombres** : chaque pas teste l'ombre, donc les rayons sont naturellement découpés par le feuillage.
- Les feuilles doivent être en alpha-test dans la passe `shadow` (voir `iris-pipeline`), sinon les rayons sont bloqués en bloc.
- Phase de Henyey-Greenstein (forte diffusion vers l'avant) : les rayons sont surtout visibles face au soleil.
- Coût maîtrisé : demi-résolution, pas jitterés (bruit bleu ou IGN), accumulation temporelle, upscale bilatéral par profondeur. Nombre de pas réglé par preset.
- Densité plus forte le matin, sous la pluie et dans les biomes humides (forêts, marais).

## Lumières réalistes « comme en vrai » (IRL lights)
- Chaque source a une température de couleur réaliste en Kelvin convertie en RGB : torche et feu ~1900 K (orange chaud), lanterne un peu plus chaude, glowstone ~3000 K, lanterne marine et end rod plus froides, feu des âmes cyan, redstone rouge, amethyste violet. Table centralisée dans `lib/lighting/emitters.glsl`.
- Atténuation proche de l'inverse du carré (ajustée pour rester lisible en jeu), au lieu de la décroissance linéaire vanilla.
- Scintillement subtil des flammes (bruit temporel lent), désactivable.
- Lumières colorées qui se mélangent (preset Haute+) : floodfill de la voxelisation des blocs lumineux d'Iris. Fallback sur la lightmap vanilla teintée en Performance/Moyen.
- Lumière tenue en main dynamique (`heldBlockLightValue`, `heldItemId`).
- Adaptation de l'œil : exposition automatique basée sur la luminance moyenne (chaîne de downsample), vitesse différente pour l'éblouissement et pour l'obscurité. Entrer dans une grotte doit sembler sombre puis s'éclaircir progressivement.

## Matériaux
- Standard LabPBR (rugosité, F0/métaux, émissif, porosité, SSS) quand un pack PBR est installé ; sinon des valeurs par défaut crédibles par type de bloc (via `block.properties`).
- BRDF : GGX + Fresnel Schlick + approximation de multidiffusion.

## Eau
- Vagues procédurales (somme de vagues + normale détaillée), réfraction, absorption selon la profondeur (eau claire peu profonde, bleu-vert foncé en profondeur), caustiques sous l'eau.
- Réflexions : SSR avec repli sur le ciel. Pas de réflexions planaires coûteuses.

## Nuages
- Cumulus volumétriques raymarchés en demi- ou quart de résolution + reconstruction temporelle (rendu en damier), plus une couche de cirrus 2D peu coûteuse.
- Option « nuages vanilla en blocs » pour les puristes.

## Post-process
- TAA avec clamp de voisinage (anti-ghosting), bloom physique par chaîne de downsample/upsample, flare léger optionnel.
- Tonemap AgX ou ACES (option), puis étalonnage (saturation, contraste, balance des blancs).
- Pas de flou de mouvement ni d'aberration chromatique activés par défaut.
