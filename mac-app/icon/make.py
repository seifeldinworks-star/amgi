"""Makes the icon of the Mac app from the icon of the phone app.

    uv run --with pillow python mac-app/icon/make.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).parent
SOURCE = HERE.parents[1] / "AmgiApp/Resources/Assets.xcassets/Premium.appiconset/AppIcon-1024.png"
# On the Mac the picture has round corners and air around it.
SIZE, SHAPE, RADIUS, SMOOTH = 1024, 824, 185, 4

mask = Image.new("L", (SHAPE * SMOOTH,) * 2)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, SHAPE * SMOOTH - 1, SHAPE * SMOOTH - 1), RADIUS * SMOOTH, 255)
icon = Image.new("RGBA", (SIZE, SIZE))
at = ((SIZE - SHAPE) // 2,) * 2
icon.paste(Image.open(SOURCE).convert("RGB").resize((SHAPE, SHAPE)), at, mask.resize((SHAPE, SHAPE)))
icon.save(HERE / "anki.icns")
icon.resize((256, 256)).save(HERE / "anki.ico")
icon.resize((256, 256)).save(HERE / "anki.png")
