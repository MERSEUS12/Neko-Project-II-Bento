"""Convierte la imagen del gato en un .ico multi-tamano para el lanzador."""
from PIL import Image

SRC = r"E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\frontend\neko protect bento.png"
OUT = r"E:\LABORATORIA IA\CONTENEDOR OVERLEY\herramientas\lanzador\icono.ico"

im = Image.open(SRC).convert("RGBA")
box = im.getbbox()            # recorta el margen transparente
im = im.crop(box)
# cuadrado perfecto con padding transparente
side = max(im.size)
canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
canvas.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
big = canvas.resize((256, 256), Image.LANCZOS)

sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
big.save(OUT, format="ICO", sizes=sizes)

# previsualizacion en PNG (fondo blanco) para comprobarlo a simple vista
bg = Image.new("RGBA", big.size, (255, 255, 255, 255))
bg.alpha_composite(big)
bg.convert("RGB").save(r"C:\Users\MERSEUS\AppData\Local\Temp\opencode\icono-256.png")
print("ico:", OUT)
