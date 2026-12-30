from reportlab.lib.colors import Color, HexColor, black, white
from reportlab.lib.units import inch
from reportlab.pdfbase.pdfmetrics import stringWidth
from reportlab.pdfgen import canvas

WIDTH, HEIGHT = 243.84, 155.52  # Legacy Pebble PPD card size, in points.
OUT = "output/pdf/evolis-pebble-calibration-card.pdf"


def label(c, text, x, y, size=5.2, color=black, centered=False):
    c.setFont("Helvetica-Bold", size)
    c.setFillColor(color)
    if centered:
        x -= stringWidth(text, "Helvetica-Bold", size) / 2
    c.drawString(x, y, text)


def main():
    c = canvas.Canvas(OUT, pagesize=(WIDTH, HEIGHT), pageCompression=1)
    c.setTitle("Evolis Pebble YMCKO Calibration Card")
    c.setAuthor("Evolis Pebble macOS interoperability project")
    c.setFillColor(white)
    c.rect(0, 0, WIDTH, HEIGHT, fill=1, stroke=0)

    # Physical margin and alignment grid.
    c.setStrokeColor(HexColor("#D9DEE5"))
    c.setLineWidth(0.22)
    for x in range(8, int(WIDTH), 8):
        c.line(x, 7, x, HEIGHT - 7)
    for y in range(8, int(HEIGHT), 8):
        c.line(7, y, WIDTH - 7, y)
    c.setStrokeColor(HexColor("#EC4B4B"))
    c.setLineWidth(1.1)
    c.rect(4, 4, WIDTH - 8, HEIGHT - 8, fill=0, stroke=1)
    c.setDash(2, 1)
    c.setStrokeColor(HexColor("#59708C"))
    c.setLineWidth(0.45)
    c.rect(10, 10, WIDTH - 20, HEIGHT - 20, fill=0, stroke=1)
    c.setDash()

    # Header and orientation mark.
    c.setFillColor(HexColor("#162536"))
    c.rect(10, HEIGHT - 25, WIDTH - 20, 15, fill=1, stroke=0)
    label(c, "EVOLIS PEBBLE - YMCKO CALIBRATION CARD", WIDTH / 2, HEIGHT - 19.5, 7.6, white, True)
    c.setFillColor(HexColor("#162536"))
    c.line(WIDTH / 2, HEIGHT - 29, WIDTH / 2, HEIGHT - 38)
    c.setFillColor(HexColor("#E64A4A"))
    c.setStrokeColor(HexColor("#E64A4A"))
    p = c.beginPath(); p.moveTo(WIDTH / 2, HEIGHT - 27); p.lineTo(WIDTH / 2 - 3, HEIGHT - 32); p.lineTo(WIDTH / 2 + 3, HEIGHT - 32); p.close()
    c.drawPath(p, fill=1, stroke=0)
    label(c, "TOP / FEED EDGE", WIDTH / 2, HEIGHT - 40, 4.6, HexColor("#162536"), True)

    # Colour swatches.
    label(c, "YMCKO + RGB", 15, 103, 6.2, HexColor("#162536"))
    swatches = [
        ("Y", Color(1, 0.88, 0)), ("M", Color(0.88, 0, 0.52)),
        ("C", Color(0, 0.68, 0.88)), ("K", black),
        ("R", Color(1, 0, 0)), ("G", Color(0, 0.72, 0)), ("B", Color(0, 0.25, 1)),
    ]
    x = 15
    for name, fill in swatches:
        c.setFillColor(fill); c.setStrokeColor(HexColor("#233648")); c.setLineWidth(.35)
        c.rect(x, 84, 16, 16, fill=1, stroke=1)
        label(c, name, x + 8, 78, 5.2, HexColor("#162536"), True)
        x += 20

    # Grayscale strip.
    label(c, "GRAY", 162, 103, 6.2, HexColor("#162536"))
    for step in range(11):
        shade = step / 10
        c.setFillColor(Color(shade, shade, shade))
        c.rect(162 + step * 6.1, 84, 6.1, 16, fill=1, stroke=0)
        label(c, str(step * 10), 165 + step * 6.1, 78, 3.8, HexColor("#162536"), True)

    # Fine text, black test and registration patterns.
    label(c, "BLACK TEXT / EDGE SHARPNESS", 15, 66, 6.2, HexColor("#162536"))
    c.setFillColor(black)
    for size, y in [(4.5, 57), (6, 49), (8, 39)]:
        c.setFont("Helvetica", size)
        c.drawString(15, y, f"{size:g} pt  AaBbCc  0123456789  / + = @ #")
    c.setStrokeColor(black)
    for index, width in enumerate((0.25, 0.45, 0.7, 1.0, 1.5)):
        x = 15 + index * 25
        c.setLineWidth(width); c.line(x, 29, x + 19, 29)
        label(c, f"{width:g}pt", x + 9.5, 24, 4, HexColor("#162536"), True)

    # Coordinate targets and cut marks.
    label(c, "X", WIDTH - 20, 12, 5, HexColor("#59708C")); label(c, "Y", 12, HEIGHT - 34, 5, HexColor("#59708C"))
    c.setStrokeColor(HexColor("#E64A4A")); c.setLineWidth(.5)
    for cx, cy in [(10, 10), (WIDTH - 10, 10), (10, HEIGHT - 10), (WIDTH - 10, HEIGHT - 10)]:
        c.line(cx - 4, cy, cx + 4, cy); c.line(cx, cy - 4, cx, cy + 4)
    c.setStrokeColor(HexColor("#162536")); c.setLineWidth(.5)
    c.circle(WIDTH - 28, 49, 9, fill=0, stroke=1); c.line(WIDTH - 39, 49, WIDTH - 17, 49); c.line(WIDTH - 28, 38, WIDTH - 28, 60)
    label(c, "REG", WIDTH - 28, 35, 4.2, HexColor("#162536"), True)
    label(c, "CR80 • 300 DPI • REV 1", WIDTH / 2, 13, 4.8, HexColor("#59708C"), True)

    c.showPage(); c.save()


if __name__ == "__main__": main()
