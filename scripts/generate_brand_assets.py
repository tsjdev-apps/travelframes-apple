"""Generate original, editable TravelFrames vectors and a native Icon Composer document."""
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1] / 'src/TravelFrames'
assets = root / 'Resources/Assets.xcassets'
icon = root / 'AppIcon.icon'
(icon / 'Assets').mkdir(parents=True, exist_ok=True)
mark = assets / 'BrandMark.imageset'
mark.mkdir(parents=True, exist_ok=True)

# Three generous open frames: a landscape over two details. No imported glyphs.
frames = [(196, 210, 632, 294), (196, 560, 288, 254), (540, 560, 288, 254)]
def vector(color):
    def rounded(x, y, w, h, r):
        return f'M{x+r} {y} H{x+w-r} Q{x+w} {y} {x+w} {y+r} V{y+h-r} Q{x+w} {y+h} {x+w-r} {y+h} H{x+r} Q{x} {y+h} {x} {y+h-r} V{y+r} Q{x} {y} {x+r} {y} Z'
    paths = ''.join(f'<path fill="{color}" fill-rule="evenodd" d="{rounded(x-21,y-21,w+42,h+42,61)} {rounded(x+21,y+21,w-42,h-42,19)}"/>' for x,y,w,h in frames)
    # Closed geometry preserves the negative space under native dark recoloring.
    paths += f'<path fill="{color}" d="M242 419 L384 298 L470 370 L594 274 L782 419 L762 444 L594 315 L470 412 L384 340 L262 444 Z"/>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{paths}</svg>\n'
for name, color in [('Mark', '#A1401F'), ('MarkDark', '#F29159')]:
    (mark / f'{name}.svg').write_text(vector(color))
(mark / 'Contents.json').write_text(json.dumps({'images': [
    {'filename': 'Mark.svg', 'idiom': 'universal'},
    {'filename': 'MarkDark.svg', 'idiom': 'universal', 'appearances': [{'appearance': 'luminosity', 'value': 'dark'}]}],
    'info': {'author': 'xcode', 'version': 1}, 'properties': {'preserves-vector-representation': True}}, indent=2)+'\n')
(icon / 'Assets/Frames.svg').write_text(vector('#A1401F'))
(icon / 'icon.json').write_text(json.dumps({
    'fill': {'automatic-gradient': 'extended-srgb:0.97,0.94,0.90,1'},
    'groups': [{'name': 'Collage frames', 'layers': [{'name': 'Landscape and details', 'image-name': 'Frames.svg',
        'fill-specializations': [{'appearance': 'dark', 'value': {'solid': 'extended-srgb:0.95,0.57,0.35,1'}}]}],
        'shadow': {'kind': 'neutral', 'opacity': 0.25}, 'translucency': {'enabled': True, 'value': 0.12}}],
    'supported-platforms': {'squares': 'shared'}}, indent=2)+'\n')
