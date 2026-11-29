# Vision portrait fixture

`astronaut.png` is the 512 × 512 NASA photograph of Eileen Collins distributed
by scikit-image 0.24.0. It is test-only and is not bundled in the application.

- Source: https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/astronaut.png
- Provenance and public-domain statement: https://scikit-image.org/docs/stable/api/skimage.data.html#skimage.data.astronaut
- NASA original: https://flic.kr/p/r9qvLn

Tests place the portrait on the left half of a neutral wide canvas, then generate
rotated and mirrored encoded representations of that same upright image. No
face identity or observation collection is persisted by the application.
