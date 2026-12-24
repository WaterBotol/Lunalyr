# Wavefield

- Author and copyright holder: Niko Dellic, © 2026.
- Source: https://github.com/niko-dellic/wavefield
- Pinned revision: `3858a657190ebd09bee704caa094e7e1fd3c6cc2`
- Licence: MIT. The complete notice is bundled as `Sources/Resources/Wavefield-LICENSE.txt`.

Lunalyr's **Wavefield** and **Wavefield Sphere** adapt the upstream Default template's free-plate field, interference and harmonic terms, domain warp, and Turbo heatmap. Wavefield uses the circular flat projection and its fisheye. Wavefield Sphere selects the upstream triplanar surface projection at its stock 42° view, radius and camera distance. The original template is retained in this directory. The native fragment shader uses analytic sphere intersection in place of Three.js's proxy mesh.

The exact upstream sources at the pinned revision are:

- [Default preset](https://github.com/niko-dellic/wavefield/blob/3858a657190ebd09bee704caa094e7e1fd3c6cc2/src/templates/default.json)
- [Field, projection, noise and colour](https://github.com/niko-dellic/wavefield/tree/3858a657190ebd09bee704caa094e7e1fd3c6cc2/src/webgl/shaders)
- [Camera setup](https://github.com/niko-dellic/wavefield/blob/3858a657190ebd09bee704caa094e7e1fd3c6cc2/src/webgl/ModalFieldRenderer.ts)
- [Peak analysis, atlas, modal projection, bank and ambient frame](https://github.com/niko-dellic/wavefield/tree/3858a657190ebd09bee704caa094e7e1fd3c6cc2/src/audio)

The Swift adaptation reads Lunalyr's existing windowed FFT and supplies Wavefield's spectral peaks and band energy alongside Lunalyr's onset envelopes. Both projections share Lunalyr's live system capture, animation clock, colour richness, audio sensitivity, Reduce Motion handling, and adaptive resolution. The desktop sphere has a fixed viewpoint. The adaptation includes the Default look, surface projection and ambient field. Other templates, the volume renderer, browser UI and demo music are outside this port.
