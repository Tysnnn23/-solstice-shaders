# Crédits

## Auteur
Solstice — shader pack réaliste pour Minecraft Java 26.2 / Iris.
Code écrit pour ce projet (développé avec l'assistance de Claude Code).

## Inspirations
Ces packs ont servi d'inspiration visuelle et d'exemples de techniques. **Aucun code n'en a été copié.**

- **Photon** — sixthsurge — <https://github.com/sixthsurge/photon> (licence MIT).
  Inspiration pour l'organisation des passes et le ciel physique. Aucun fichier repris à ce jour ;
  si du code Photon est un jour adapté, sa notice MIT complète sera ajoutée ci-dessous et en tête
  des fichiers concernés.
- **Complementary Shaders / Unbound** — EminGT — <https://www.complementary.dev/>
  Inspiration pour l'ambiance des lumières et des dimensions. Inspiration uniquement.
- **Chocapic13's Shaders** — Chocapic13 — <https://www.curseforge.com/minecraft/customization/chocapic13-shaders>
  Inspiration pour les volumétriques et le rendu de secours de la pluie (nappe d'origine
  blanchie et translucide). Inspiration uniquement.
- **BSL Shaders** — CaptTatsu — <https://capttatsu.com/bslshaders/>
  Inspiration pour le rendu de secours de la pluie. Inspiration uniquement, aucun code repris.

- **Derivative** (et ses variantes Derivative Remastered, DERCODE, Derivative Reborn) — skeeder461 et contributeurs —
  <https://www.curseforge.com/minecraft/shaders/derivative-remastered>
  Référence visuelle pour la 1.10.0 (couleur de l'eau, pluie, ombres, ciel) et la 1.13.0 (vue sous l'eau,
  houle douce), étudiée uniquement sur captures d'écran publiques. **Aucun code téléchargé, lu ni repris.**

- **Bliss**, **Solas**, **Super Duper Vanilla** et **Photon** — références visuelles pour la 1.14.0, étudiées uniquement
  sur captures d'écran publiques : planète à anneaux au-dessus de l'île de l'End (Bliss, Super Duper Vanilla),
  ciel de l'End sombre et profond avec nébuleuse (Photon, Solas), brume du Nether épaisse et lumineuse (Bliss),
  plus contrastée et en couches (Photon), lave à croûte, étincelles et cendre (Solas, Super Duper Vanilla).
  Palette de la nébuleuse de l'End inspirée de Complementary Unbound. **Aucun code téléchargé, lu ni repris.**

- **Distant Horizons** — James Seibel et contributeurs — <https://gitlab.com/distant-horizons-team/distant-horizons> ;
  **Voxy** — MCRcortex — <https://github.com/MCRcortex/voxy>.
  Solstice utilise uniquement leurs interfaces pour les packs de shaders (programmes `dh_*` d'Iris,
  `voxy.json` et patchs de Voxy). Aucun code de ces mods ni des packs qui les supportent n'a été repris.

## Code tiers
Aucun code tiers n'est inclus dans le pack pour l'instant.

## Références techniques
Techniques publiques, réimplémentées pour Solstice :

- **Atmosphère** — E. Bruneton, F. Neyret, *Precomputed Atmospheric Scattering* (2008) ;
  S. Hillaire, *A Scalable and Production Ready Sky and Atmosphere Rendering Technique* (EGSR 2020) :
  coefficients Rayleigh/Mie/ozone, LUT de vue du ciel.
- **Fonction de phase Mie** — W. Cornette, J. Shanks (1992) ; Henyey–Greenstein (1941).
- **Corps noir → couleur** — Kang et al., *Design of advanced color temperature control system for HDTV applications* (2002), approximation de Planck.
- **BRDF** — Walter et al., *Microfacet Models for Refraction* (GGX, 2007) ; Smith height-correlated visibility (Heitz 2014) ;
  B. Karis, *Physically Based Shading on Mobile* (approximation de la BRDF d'environnement, 2014).
- **LabPBR** — format de textures PBR de la communauté ShaderLABS : <https://shaderlabs.org/wiki/LabPBR_Material_Standard>.
- **Tonemap AgX** — T. Sobotka (AgX) ; approximation polynomiale de B. Wrensch (2023).
- **Tonemap ACES** — approximation « fitted » de S. Hill (MJP / ACES RRT+ODT).
- **Bruit IGN** — J. Jimenez, *Next Generation Post Processing in Call of Duty: Advanced Warfare* (2014).
- **Séquence R2** — M. Roberts, *The Unreasonable Effectiveness of Quasirandom Sequences* (2018).
- **Hash entier** — C. Wellons, *lowbias32* (2018).
- **Encodage octaédrique des normales** — Cigolle et al., *A Survey of Efficient Representations for Independent Unit Vectors* (JCGT 2014).
- **Parallax occlusion mapping** — N. Tatarchuk, *Practical Parallax Occlusion Mapping* (SIGGRAPH 2006) ; hauteur lue dans l'alpha de la normal map (LabPBR).
- **Ombres de contact** — marche de rayon en espace écran vers la lumière (technique courante, réécrite ici).
- **Caustiques** — luminosité = inverse du jacobien de la réfraction de la surface (optique géométrique).
- **PCSS** — R. Fernando, *Percentage-Closer Soft Shadows* (NVIDIA, 2005) ; disque de Vogel pour l'échantillonnage.
- **GTAO** — J. Jimenez, X. Wu, A. Pesce, A. Jarabo, *Practical Real-Time Strategies for Accurate Indirect Occlusion* (2016), y compris l'approximation multi-rebond.
- **Lumière volumétrique** — intégration par segments homogènes (S. Hillaire, *Physically Based and Unified Volumetric Rendering in Frostbite*, 2015).
- **TAA** — B. Karis, *High Quality Temporal Supersampling* (SIGGRAPH 2014) ; clipping de variance (M. Salvi, 2016) ; historique Catmull-Rom 5 taps.
- **Netteté adaptative** — inspirée de *Contrast Adaptive Sharpening* (AMD FidelityFX, T. Lottes), réimplémentation simplifiée.
- **Effet Purkinje** — réponse des bâtonnets (vision scotopique), approximation empirique en sRGB linéaire.
- **Harmoniques sphériques pour l'irradiance** — R. Ramamoorthi, P. Hanrahan, *An Efficient Representation for Irradiance Environment Maps* (2001).
- **Lumières colorées par propagation (floodfill)** — principe des « light propagation volumes » (A. Kaplanyan, *Cascaded Light Propagation Volumes*, Crytek 2009), ici en version simple : diffusion voisin à voisin dans une grille de voxels, sur le modèle de la propagation de lumière de Minecraft. La voxelisation dans le passage d'ombre est une technique courante des packs Iris ; implémentation écrite pour Solstice.
- **Températures de couleur des sources** — valeurs usuelles de photographie (bougie ~1800 K, ampoule à incandescence ~2700 K, lumière du jour ~6500 K) converties avec l'approximation de Planck ci-dessus.
- **Eau** — absorption de l'eau pure d'après R. Pope, E. Fry (*Absorption spectrum (380–700 nm) of pure water*, 1997), valeurs arrondies et ajustées ; vagues à crêtes fines (forme exp(sin) répandue dans les démos d'océan procédural, réécrite) ; caustiques par conservation de l'énergie (inverse du jacobien du rayon réfracté, cf. E. Bruneton, *Real-time realistic ocean lighting*, 2010).
- **Surfaces mouillées** — S. Lagarde, *Water drop 2b – Dynamic rain and its effects* (2013) : assombrissement selon la porosité, flaques.
- **SSR** — M. McGuire, M. Mara, *Efficient GPU Screen-Space Ray Tracing* (JCGT 2014) pour le principe de la marche en espace écran ; raffinement par dichotomie.
- **Fenêtre de Snell / réflexion totale interne** — optique classique (loi de Snell-Descartes, n = 1,33).
- **Nuages volumétriques** — A. Schneider, N. Vos, *The Real-time Volumetric Cloudscapes of Horizon Zero Dawn* (SIGGRAPH 2015) : bruit Perlin-Worley, carte météo, érosion des bords, effet « powder » ; S. Hillaire, *Physically Based Sky, Atmosphere and Cloud Rendering in Frostbite* (2016) et *Physically Based and Unified Volumetric Rendering in Frostbite* (2015) : intégration qui conserve l'énergie, phase à deux lobes ; M. Wrenninge et al., *Oz: The Great and Volumetric* (SIGGRAPH 2013) : approximation de la diffusion multiple par octaves. Implémentation écrite pour Solstice, texture de bruit générée par nos soins (`tools/gen_noise.py`).
- **Bruit de Worley** — S. Worley, *A Cellular Texture Basis Function* (1996).
- **Brouillards du Nether et de l'End** — même intégration par segments que la lumière volumétrique (Hillaire 2015) ; couleurs de brume du Nether prises de l'uniform vanilla `fogColor` ; flashs de l'End via les uniforms Iris `endFlashPosition` / `endFlashIntensity`. Implémentation écrite pour Solstice.
- **Ondulation de l'air chaud** — distorsion d'image par bruit défilant, technique courante (réécrite).
- **Bloom** — J. Jimenez, *Next Generation Post Processing in Call of Duty: Advanced Warfare* (SIGGRAPH 2014) : chaîne de flous multi-échelles, filtre tente, moyenne de Karis ; échantillonnage bicubique B-spline en 4 lectures bilinéaires (C. Sigg, M. Hadwiger, *Fast Third-Order Texture Filtering*, GPU Gems 2, 2005).
- **Reflets d'objectif** — fantômes le long de l'axe soleil–centre de l'image (principe classique des flares d'objectif), réimplémentation simple.
- **Parcours de grille de voxels (path tracing)** — J. Amanatides, A. Woo, *A Fast Voxel Traversal Algorithm for Ray Tracing* (Eurographics 1987).
- **Échantillonnage en cosinus de l'hémisphère, accumulation temporelle reprojetée** — techniques classiques de l'éclairage global en temps réel, réimplémentées.
- **Rééchantillonnage d'importance pour choisir la lumière** — J. Talbot, D. Cline, P. Egbert, *Importance Resampling for Global Illumination* (EGSR 2005) ; idée popularisée par ReSTIR (B. Bitterli et al., SIGGRAPH 2020). Version simple (sans réutilisation spatiale), réimplémentée.
- **Absorption de l'eau** — ordres de grandeur d'après R. M. Pope, E. S. Fry, *Absorption spectrum (380–700 nm) of pure water* (Applied Optics 1997) et les types d'eaux de N. G. Jerlov ; coefficients ajustés à la main.
- **Rebonds multiples par réutilisation de l'image précédente, reflets hybrides écran + voxels texturés depuis l'atlas** — idées répandues dans les packs voxel/RT (dont Photon et Complementary pour l'esprit) ; implémentation propre à Solstice, aucun code repris.
- **Gouttes sur l'objectif** (sortie de l'eau) — technique procédurale propre à Solstice (gouttes en grille, lentille inversée) ; idée générale répandue dans les jeux, aucun code repris.
- **Profondeur de champ** — modèle de la lentille mince (cercle de confusion) ; flou par collecte sur un disque de Vogel, technique courante réimplémentée.
- **Flou de mouvement** — vitesse par pixel reconstruite depuis la profondeur (G. Rosado, *Motion Blur as a Post-Processing Effect*, GPU Gems 3, 2007).
- **Éclairs** — un coup de foudre est une suite de décharges en retour espacées de quelques dizaines de millisecondes (V. Rakov, M. Uman, *Lightning: Physics and Effects*, 2003) : scintillement procédural écrit pour Solstice.
- **Neige scintillante** — paillettes par cellules dont l'orientation dépend du regard, technique courante (cf. « glints » procéduraux), réimplémentée.
- **Terrain lointain** — interfaces documentées par Iris (programmes `dh_terrain`, `dh_water`, `dhDepthTex0/1`, `dhProjection`) et par Voxy (`voxy.json`, `voxy_emitFragment`, `vxDepthTexOpaque/Trans`, `vxProjInv`) ; implémentation écrite pour Solstice.
- **Matières générées depuis les textures** — lire un relief dans la luminosité de la texture est une idée répandue dans les packs (les « generated normals » de Complementary, entre autres) ; biseau par texel et variation de brillance écrits pour Solstice, aucun code repris.
- **Ombres du terrain lointain** — marche en espace écran vers le soleil dans la profondeur du terrain lointain, sur le principe des ombres de contact (cf. McGuire, Mara 2014 ci-dessus).
- **Path tracing en mouvement** — durée d'historique qui pilote le rayon du filtre et reconstruction de l'historique des zones découvertes : C. Schied et al., *Spatiotemporal Variance-Guided Filtering* (HPG 2017) ; D. Zhdan, *ReBLUR: A Hierarchical Recurrent Denoiser* (Ray Tracing Gems II, 2021). Version très simplifiée, réimplémentée.
- **Impacts de pluie sur l'eau** — les gouttes ne déforment que la normale de l'eau, comme le font Chocapic13, BSL et Bliss pour leurs ronds de pluie (observation du rendu, aucun code repris) ; forme de l'onde d'après Lagarde 2013 ci-dessus.
- **Pluie réaliste (1.10.0)** — vitesse de chute et taille des gouttes d'après R. Gunn, G. Kinzer, *The Terminal Velocity of Fall for Water Droplets in Stagnant Air* (J. Meteorology 1949) ; couronne et gouttelettes de rebond d'après les observations de A. M. Worthington, *A Study of Splashes* (1908) ; ondes d'impact et flaques d'après Lagarde 2013 ci-dessus. Implémentation écrite pour Solstice.
- **Couleur de l'eau par biome** — la teinte d'eau vanilla du biome module l'absorption et la turbidité ; types d'eaux de Jerlov ci-dessus. Implémentation écrite pour Solstice.
- **Vagues naturelles** — houle et clapot sur une grille de vecteurs d'onde périodique, dispersion en eau profonde (ω² = g·k), filtrage selon l'empreinte du pixel ; principe des spectres d'océan (J. Tessendorf, *Simulating Ocean Water*, 2001), version très simplifiée sans FFT.
- **Ombres « réalistes »** — penumbre de contact d'après R. Fernando, *Percentage-Closer Soft Shadows* (NVIDIA 2005) ; récepteur plan et biais par plan de profondeur d'après J. Isidoro, *Shadow Mapping: GPU-based Tips and Techniques* (GDC 2006) ; taille angulaire réelle du soleil (≈ 0,27°). Implémentation écrite pour Solstice.
- **Lumière des blocs qui ne traverse plus les murs** — propagation par octants dans la grille de voxels (variante directionnelle des « light propagation volumes », Kaplanyan 2009 ci-dessus) servant de plafond au niveau de lumière vanilla. Implémentation écrite pour Solstice.
- **Profondeur de champ (réécriture 1.10.0)** — séparation champ proche / champ propre et collecte en spirale à rayon par pixel d'après J. Jimenez, *Next Generation Post Processing in Call of Duty: Advanced Warfare* (SIGGRAPH 2014), avec une règle de recouvrement sans halo. Implémentation écrite pour Solstice.
- **Lumière volumétrique colorée par le verre** — même lecture de la carte d'ombres colorée que les surfaces, appliquée à chaque pas de la marche (Hillaire 2015 ci-dessus).
- **Rebond du soleil (1.11.0)** — *reflective shadow maps* : C. Dachsbacher, M. Stamminger, *Reflective Shadow Maps* (I3D 2005) ; filtrage et historique repris du path tracing de Solstice. Idée de « propager le rebond du soleil » aussi présente dans les forks GI de Complementary (Reimagined GI Fork) et dans Photon, vus uniquement en jeu et en captures : aucun code repris.
- **Lumière du jour en intérieur, rayons et poussière** — diffusion simple par une poussière à fonction de phase Henyey–Greenstein (ci-dessus) ; idée des rayons « qui savent qu'ils sont dans une pièce » inspirée des *scene-aware light shafts* de Complementary (observation du rendu, aucun code repris). Test de toit par parcours de voxels (Amanatides & Woo ci-dessus).
- **Adaptation de l'œil** — exposition automatique d'après K. Narkowicz, *Automatic Exposure* (2016) ; idée d'une adaptation complète en intérieur inspirée d'Alpha Piscium (observation, aucun code repris).
- **Lumière à travers les portes ajourées** — part des trous lue dans l'alpha des textures vanilla de la 26.2 ; propagation et rayons dans la grille de voxels (Kaplanyan 2009, Amanatides & Woo ci-dessus). Idée générale des lumières colorées qui passent par les ouvertures : Just Colored Lighting et Reimagined GI Fork, observés en jeu seulement.
- **Eau au soleil bas (1.11.0)** — lueur des crêtes par diffusion simple dans une lame mince d'eau (épaisseur réelle de la crête) ; rugosité de la mer d'après C. Cox, W. Munk, *Measurement of the Roughness of the Sea Surface from Photographs of the Sun's Glitter* (1954).
- **Occlusion des reflets** — S. Lagarde, C. de Rousiers, *Moving Frostbite to Physically Based Rendering* (SIGGRAPH 2014) : occlusion spéculaire depuis l'AO ; occlusion d'horizon de la face d'après Marmoset (*Horizon Occlusion for Normal Mapped Reflections*) ; AO multi-rebond (Jimenez 2016 ci-dessus).
- **Disque du soleil dans les reflets** — lumière sphérique par point représentatif : B. Karis, *Real Shading in Unreal Engine 4* (SIGGRAPH 2013) ; E. Hammon, *PBR Diffuse Lighting for GGX+Smith Microsurfaces* (GDC 2017).
- **Anticrénelage des reflets** — Y. Tokuyoshi, A. Kaplanyan, *Improved Geometric Specular Antialiasing* (I3D 2019).
- **Métaux LabPBR** — F0 et teinte des bords (F82) : N. Hoffman, *Generalization of Adobe's Fresnel Model* (2019) ; A. Kutz et al., *Novel aspects of the Adobe Standard Material* (2021) ; valeurs F0 du standard LabPBR.
- **Lumière de la pièce** — modèle de la sphère intégrante (méthode « split-flux » de l'éclairage naturel, R. G. Hopkinson et al., *Daylighting*, 1966) : lumière entrée par les ouvertures × ρ/(1−ρ) ; ciel moyen sur l'horizon par harmoniques sphériques (Ramamoorthi & Hanrahan ci-dessus). Estimation de la pièce à l'écran, écrite pour Solstice.
- **Monde de test** — pack de données écrit pour Solstice (commandes vanilla de la 26.2) ; aucune carte ni structure reprise.
- **Rayons de soleil en intérieur (1.12.0)** — poussière à diffusion vers l'avant par l'approximation delta-Eddington : J. H. Joseph, W. J. Wiscombe, J. A. Weinman, *The Delta-Eddington Approximation for Radiative Flux Transfer* (J. Atmos. Sci. 1976) ; phase Henyey–Greenstein (ci-dessus). Implémentation écrite pour Solstice.
- **Rayons de soleil réfléchis** — méthode de l'image (le soleil vu dans un sol miroir est une source symétrique sous le plan), réflectance de Fresnel d'après C. Schlick, *An Inexpensive BRDF Model for Physically-based Rendering* (1994). Implémentation écrite pour Solstice.
- **Halos des lampes** — diffusion simple d'une source ponctuelle dans un milieu d'épaisseur optique τ (part diffusée 1 − e^(−τ)) ; marche volumétrique de Hillaire 2015 (ci-dessus). Implémentation écrite pour Solstice.
- **Exposition locale** — K. He, J. Sun, X. Tang, *Guided Image Filtering* (ECCV 2010) ; K. He, J. Sun, *Fast Guided Filter* (2015) ; principe d'après B. Wronski, *Local tonemapping for games* (2022) ; lecture B-spline d'après C. Sigg, M. Hadwiger, *Fast Third-Order Texture Filtering* (GPU Gems 2, 2005). Implémentation écrite pour Solstice.
- **GI en espace écran** — masque de visibilité par secteurs : O. Therrien, Y. Levesque, G. Gilet, *Screen Space Indirect Lighting with Visibility Bitmask* (2023), sur la base des tranches de GTAO (Jimenez 2016 ci-dessus) ; partage d'énergie avec la lumière de la pièce et le rebond du soleil écrit pour Solstice. Aucun code repris.
- **Ombres des lampes sans path tracing** — choix de la lumière par RIS (Talbot 2005 ci-dessus), rayons dans la grille de voxels (Amanatides & Woo ci-dessus), accumulation sur 16 images. Implémentation écrite pour Solstice.
- **Reflets dansants** — motif des caustiques par le jacobien de l'application de réflexion par les normales des vagues (la lumière se concentre où l'aire de l'image rétrécit) ; Fresnel de l'eau (Schlick ci-dessus). Implémentation écrite pour Solstice.
- **Nuit réaliste (1.13.0)** — vision scotopique et mésopique : W. Thompson, P. Shirley, J. Ferwerda, *A Spatial Post-Processing Algorithm for Images of Night Scenes* (JGT 2002) ; A. Kirk, J. O'Brien, *Perceptually Based Tone Mapping for Low-Light Conditions* (SIGGRAPH 2011) ; luminance scotopique d'après G. W. Larson, H. Rushmeier, C. Piatko, *A Visibility Matching Tone Reproduction Operator for High Dynamic Range Scenes* (IEEE TVCG 1997). Ciel nocturne d'après H. W. Jensen et al., *A Physically-Based Night Sky Model* (SIGGRAPH 2001) ; loi de phase de la lune d'après *Allen's Astrophysical Quantities* ; lueur du ciel par la fonction de van Rhijn ; masse d'air d'après Rozenberg (1966). Implémentation écrite pour Solstice.
- **Éclairs réalistes** — canal en marche aléatoire avec branches : T. Reed, B. Wyvill, *Visual Simulation of Lightning* (SIGGRAPH 1994) ; lueur, halo et éclairage de la scène : T. Kim, M. Lin, *Physically Based Animation and Rendering of Lightning* (2004) ; arcs en retour d'après Rakov & Uman (ci-dessus) ; irradiance d'une source linéaire finie (forme fermée classique). Implémentation écrite pour Solstice.
- **Nuages réalistes** — A. Schneider, N. Vos, *The Real-time Volumetric Cloudscapes of Horizon Zero Dawn* (SIGGRAPH 2015) ; A. Schneider, *Nubis: Authoring Real-Time Volumetric Cloudscapes with the Decima Engine* (SIGGRAPH 2017) ; diffusion multiple par octaves : M. Wrenninge, C. Kulla, V. Lundqvist, *Oz: The Great and Volumetric* (SIGGRAPH 2013) ; S. Hillaire, *Physically Based Sky, Atmosphere and Cloud Rendering in Frostbite* (SIGGRAPH 2016) ; approximation à deux flux pour les nuages épais. Implémentation écrite pour Solstice.
- **Vue sous l'eau** — loi de Snell, fenêtre de Snell et réflexion totale (optique classique) ; loi de Beer–Lambert ; coefficient d'atténuation diffuse et lumière descendante d'après C. D. Mobley, *Light and Water* (1994) ; caustiques par l'inverse du jacobien de la réfraction (Watt 1990 ci-dessous) ; somme d'ondes planes à dispersion en eau profonde (Tessendorf 2001 ci-dessus). Rendu inspiré de Derivative, d'après ses captures publiques uniquement : aucun code lu ni repris.
- **Houle douce** — spectre de type JONSWAP et étalement directionnel : J. Fréchot, *Realistic Simulation of Ocean Surface Using Wave Spectra* (GRAPP 2006) ; vagues non résolues changées en rugosité : E. Bruneton, F. Neyret, N. Holzschuch, *Real-time Realistic Ocean Lighting using Seamless Transitions from Geometry to BRDF* (Eurographics 2010) et M. Olano, D. Baker, *LEAN Mapping* (I3D 2010) ; pentes de la mer d'après Cox & Munk (ci-dessus) ; marche de parallaxe d'après N. Tatarchuk, *Practical Parallax Occlusion Mapping* (2006). Aspect inspiré de Derivative et Photon (captures d'écran seulement, aucun code lu ni repris).
- **Lumière dans l'eau (rétrodiffusion)** — A. Morel, *Optical Properties of Pure Water and Pure Sea Water* (1974) ; T. J. Petzold, *Volume Scattering Functions for Selected Ocean Waters* (SIO 72-78, 1972) ; Z. Lee et al., modèle de réflectance des eaux peu profondes (Applied Optics 1998 et 1999) ; H. Gordon et al. (JGR 1988).
- **Reflets dansants nets** — caustiques de pli et limite par la taille du soleil : M. V. Berry, C. Upstill, *Catastrophe Optics* (Progress in Optics 18, 1980) ; M. Watt, *Light-Water Interaction using Backward Beam Tracing* (SIGGRAPH 1990) ; creux pointus des petites rides : G. D. Crapper (J. Fluid Mech. 1957) ; D. K. Lynch, W. Livingston, *Color and Light in Nature*.
- **Lampes réalistes** — carré inverse fenêtré : B. Karis, *Real Shading in Unreal Engine 4* (SIGGRAPH 2013, ci-dessus) ; couleurs des sources par le lieu de Planck (Kang et al. 2002, déjà utilisé) ; baisse de saturation près de la source d'après l'adaptation chromatique partielle (von Kries). Implémentation écrite pour Solstice.

- **Planète à anneaux de l'End (1.14.0)** — rayons et profondeurs optiques des anneaux de Saturne : J. Cuzzi et al., *Ring Structure and Evolution* (dans *Saturn from Cassini-Huygens*, 2009) ; J. Colwell et al. (2009), occultations UVIS de Cassini. Luminosité des anneaux par diffusion simple : S. Chandrasekhar, *Radiative Transfer* (1960) ; faces éclairée et non éclairée d'après J. Cuzzi et al. (1984) ; fonction de phase Henyey–Greenstein (1941). Assombrissement au bord : M. Minnaert (1941). Images de référence : Cassini ISS / NASA-JPL (dont *In Saturn's Shadow*, 2006). Anticrénelage par empreinte analytique du pixel, dans l'esprit des articles d'Iñigo Quilez. Implémentation écrite pour Solstice.
- **Nether profond (1.14.0)** — croûte de lave par bruit cellulaire : S. Worley, *A Cellular Texture Basis Function* (SIGGRAPH 1996) ; décalage des pas de brume par *interleaved gradient noise* (J. Jimenez, 2014) ; parcours de grille d'Amanatides & Woo (ci-dessus) pour les étincelles ; éclat de la lave selon la loi de Stefan–Boltzmann et couleurs du corps noir (Kang et al. 2002) ; éclairement par un hémisphère lumineux uniforme ; intégration de la brume conservant l'énergie et formule exacte du brouillard en hauteur. Implémentation écrite pour Solstice.
- **Eau qui coule (1.15.0)** — bruit défilant aligné sur le courant (idée classique des *flow maps*) ; règle de hauteur des coins des fluides de Minecraft (`LiquidBlockRenderer`) pour repérer les pieds de chute ; aspect des cascades étudié sur captures publiques de Photon, Complementary et Bliss, aucun code repris. Implémentation écrite pour Solstice.
- **Grottes sombres et lampes douces (1.15.0)** — adaptation de l'œil limitée dans l'obscurité (littérature générale sur l'*eye adaptation*) ; atténuation en carré inverse fenêtrée (Karis 2013, ci-dessus) ; rendu doux des torches et lanternes inspiré de Complementary Reimagined, étudié uniquement sur captures publiques, aucun code repris. Implémentation écrite pour Solstice.
