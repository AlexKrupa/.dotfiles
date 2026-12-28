"""Tests for ~/.local/bin/avd2svg. They need `resvg` and `magick`.

Run: python3 ~/.local/share/avd2svg/test_avd2svg.py
"""

import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

SCRIPT = Path.home() / ".local/bin/avd2svg"
SVG = "{http://www.w3.org/2000/svg}"
NAMESPACES = (
    'xmlns:android="http://schemas.android.com/apk/res/android" '
    'xmlns:aapt="http://schemas.android.com/aapt"'
)
CLEAR = (0, 0, 0, 0)
RED = (255, 0, 0, 255)
GREEN = (0, 255, 0, 255)
BLUE = (0, 0, 255, 255)
GRAY = (128, 128, 128, 255)
SQUARE = "M0,0h10v10h-10z"


def vector(body, attributes=""):
    return (
        f'<vector {NAMESPACES} android:width="10dp" android:height="10dp" '
        f'android:viewportWidth="10" android:viewportHeight="10" {attributes}>{body}</vector>'
    )


def path(attributes, data=SQUARE, body=""):
    return f'<path android:pathData="{data}" {attributes}>{body}</path>'


def fill(color, data=SQUARE):
    return path(f'android:fillColor="{color}"', data)


def gradient(attributes, items=""):
    return (
        '<aapt:attr name="android:fillColor">'
        f"<gradient {attributes}>{items}</gradient></aapt:attr>"
    )


class Avd2SvgTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        (self.root / ".git").mkdir()
        self.res = self.root / "app/src/main/res"
        self.icon = self.res / "drawable/icon.xml"

    def write(self, file, text):
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")
        return file

    def colors(self, body, res=None, folder="values"):
        self.write((res or self.res) / folder / "colors.xml", f"<resources>{body}</resources>")

    def run_script(self, *arguments):
        return subprocess.run(
            [sys.executable, str(SCRIPT), *map(str, arguments)], capture_output=True, timeout=20
        )

    def convert(self, xml, file=None):
        result = self.run_script(self.write(file or self.icon, xml))
        self.assertEqual((result.returncode, result.stderr), (0, b""))
        return result.stdout

    def render(self, xml, file=None, size=10):
        """Returns a function that gives the RGBA color of the pixel at (x, y)."""
        image = self.root / "image.png"
        subprocess.run(
            ["resvg", "-w", str(size), "-", str(image)],
            input=self.convert(xml, file), check=True, capture_output=True,
        )
        raw = subprocess.run(
            ["magick", str(image), "-depth", "8", "rgba:-"], check=True, capture_output=True
        ).stdout
        return lambda x, y: tuple(raw[(y * size + x) * 4 : (y * size + x) * 4 + 4])

    def assert_color(self, actual, expected, delta=2):
        for channel, target in zip(actual, expected):
            self.assertAlmostEqual(channel, target, delta=delta, msg=f"{actual} != {expected}")

    def assert_fails(self, *arguments):
        result = self.run_script(*arguments)
        self.assertEqual((result.returncode, result.stdout), (1, b""))
        self.assertEqual(len(result.stderr.decode().splitlines()), 1, result.stderr)

    # Input

    def test_rejects_other_broken_and_missing_files(self):
        self.assert_fails(self.write(self.icon, "<shape/>"))
        self.assert_fails(self.write(self.icon, "<vector>"))
        self.assert_fails(self.write(self.icon, ""))
        self.assert_fails(self.write(self.icon, '<?xml version="1.0" encoding="no-such"?><vector/>'))
        self.assert_fails(self.root / "missing.xml")
        self.assert_fails(self.root)
        self.assert_fails()

    def test_rejects_vector_without_a_usable_viewport(self):
        self.assert_fails(self.write(self.icon, f"<vector {NAMESPACES}/>"))
        self.assert_fails(
            self.write(self.icon, f'<vector {NAMESPACES} android:viewportWidth="0" android:viewportHeight="1"/>')
        )

    def test_converts_file_outside_a_repo_and_module(self):
        with tempfile.TemporaryDirectory() as folder:
            pixel = self.render(vector(fill("@color/red")), Path(folder) / "icon.xml")

        self.assert_color(pixel(5, 5), GRAY)

    def test_scales_viewport_to_size(self):
        svg = ET.fromstring(
            self.convert(
                f'<vector {NAMESPACES} android:width="24dp" android:height="12.5dp" '
                'android:viewportWidth="960" android:viewportHeight="480"/>'
            )
        )

        self.assertEqual((svg.get("width"), svg.get("height")), ("24", "12.5"))
        self.assertEqual(svg.get("viewBox"), "0 0 960 480")

    def test_stretches_viewport_with_different_aspect_ratio(self):
        pixel = self.render(
            f'<vector {NAMESPACES} android:width="10dp" android:height="10dp" '
            f'android:viewportWidth="10" android:viewportHeight="20">{fill("#f00", "M0,0h10v20h-10z")}</vector>'
        )

        self.assertEqual((pixel(0, 5), pixel(9, 5)), (RED, RED))

    # Root

    def test_keeps_background_transparent(self):
        pixel = self.render(vector(fill("#f00", "M0,0h5v10h-5z")))

        self.assertEqual((pixel(2, 5), pixel(7, 5)), (RED, CLEAR))

    def test_applies_root_alpha_to_overlapping_paths_once(self):
        pixel = self.render(vector(fill("#f00") + fill("#0f0"), 'android:alpha="0.5"'))

        self.assert_color(pixel(5, 5), (0, 255, 0, 128))

    def test_tints_colors_and_keeps_their_alpha(self):
        pixel = self.render(vector(fill("#80ff0000"), 'android:tint="#0000ff"'))

        self.assert_color(pixel(5, 5), (0, 0, 255, 128))

    def test_applies_tint_alpha(self):
        pixel = self.render(vector(fill("#f00"), 'android:tint="#800000ff"'))

        self.assert_color(pixel(5, 5), (0, 0, 255, 128))

    def test_tints_with_multiply_mode(self):
        pixel = self.render(
            vector(fill("#ff8000"), 'android:tint="#808080" android:tintMode="multiply"')
        )

        self.assert_color(pixel(5, 5), (128, 64, 0, 255))

    def test_tints_theme_color_gray(self):
        pixel = self.render(vector(fill("#f00"), 'android:tint="?attr/colorControlNormal"'))

        self.assert_color(pixel(5, 5), GRAY)

    # Paths

    def test_reads_color_formats_with_alpha_first(self):
        for color, expected in {
            "#f00": RED,
            "#800f": (0, 0, 255, 136),
            "#00FF00": GREEN,
            "#800000ff": (0, 0, 255, 128),
        }.items():
            with self.subTest(color):
                self.assert_color(self.render(vector(fill(color)))(5, 5), expected)

    def test_multiplies_color_alpha_and_fill_alpha(self):
        pixel = self.render(vector(path('android:fillColor="#80ff0000" android:fillAlpha="0.5"')))

        self.assert_color(pixel(5, 5), (255, 0, 0, 64), delta=4)

    def test_draws_no_path_without_colors(self):
        self.assertEqual(self.render(vector(path("")))(5, 5), CLEAR)

    def test_draws_stroke(self):
        svg = ET.fromstring(
            self.convert(
                vector(
                    path(
                        'android:strokeColor="#00f" android:strokeWidth="2" android:strokeAlpha="0.5" '
                        'android:strokeLineCap="round" android:strokeLineJoin="bevel" '
                        'android:strokeMiterLimit="7"'
                    )
                )
            )
        )

        stroke = svg.find(f".//{SVG}path")
        self.assertEqual(stroke.get("fill"), "none")
        self.assertEqual(stroke.get("stroke"), "#0000ff")
        self.assertEqual(stroke.get("stroke-width"), "2")
        self.assertEqual(stroke.get("stroke-opacity"), "0.5")
        self.assertEqual(stroke.get("stroke-linecap"), "round")
        self.assertEqual(stroke.get("stroke-linejoin"), "bevel")
        self.assertEqual(stroke.get("stroke-miterlimit"), "7")

    def test_applies_fill_type(self):
        ring = "M0,0h10v10h-10zM3,3h4v4h-4z"

        self.assertEqual(self.render(vector(fill("#f00", ring)))(5, 5), RED)
        even_odd = path('android:fillColor="#f00" android:fillType="evenOdd"', ring)
        self.assertEqual(self.render(vector(even_odd))(5, 5), CLEAR)

    def trimmed_line(self, attributes, data="M0,5h10"):
        pixel = self.render(
            vector(path(f'android:strokeColor="#f00" android:strokeWidth="4" {attributes}', data))
        )
        return "".join("#" if pixel(x, 5) == RED else "." for x in range(10))

    def test_trims_path(self):
        start, end, offset = (f"android:trimPath{name}" for name in ("Start", "End", "Offset"))

        self.assertEqual(self.trimmed_line(f'{start}="0.2" {end}="0.7"'), "..#####...")
        self.assertEqual(self.trimmed_line(f'{end}="0.5" {offset}="0.7"'), "##.....###")
        self.assertEqual(self.trimmed_line(f'{end}="0"'), "..........")

    def test_trims_each_path_command(self):
        half = 'android:trimPathEnd="0.5"'

        for data in (
            "M0,5L10,5",
            "m0,5 5,0 5,0",
            "M0,5H10",
            "M0,5C2,5 8,5 10,5",
            "M0,5c1,0 4,0 5,0s4,0 5,0",
            "M0,5Q5,5 10,5",
            "M0,5q2.5,0 5,0t5,0",
            "M0,5A900000,900000 0 0,1 10,5",
            "M0,5a900000,900000 0 0110,0",
        ):
            with self.subTest(data):
                self.assertEqual(self.trimmed_line(half, data), "#####.....")

    def test_trims_first_contour_and_hides_the_others(self):
        contours = "M3,5M0,5h5M5,5h5"

        self.assertEqual(self.trimmed_line('android:trimPathEnd="1"', contours), "##########")
        self.assertEqual(self.trimmed_line('android:trimPathEnd="0.6"', contours), "###.......")

    # Groups

    def test_transforms_group_around_pivot(self):
        square = fill("#f00", "M0,0h2v2h-2z")
        for attributes, position in {
            'android:translateX="4" android:translateY="6"': (5, 7),
            'android:rotation="90" android:pivotX="5" android:pivotY="5"': (9, 1),
            'android:rotation="180" android:pivotX="5" android:pivotY="5"': (9, 9),
            'android:scaleX="-1" android:pivotX="5"': (9, 1),
            'android:scaleY="4"': (1, 7),
            'android:rotation="90" android:scaleX="2" android:pivotX="2" android:pivotY="2" '
            'android:translateY="4"': (3, 3),
        }.items():
            with self.subTest(attributes):
                pixel = self.render(vector(f"<group {attributes}>{square}</group>"))
                self.assertEqual(pixel(*position), RED)

    def test_clips_later_siblings_in_the_group(self):
        clip = '<clip-path android:pathData="M0,0h5v10h-5z"/>'
        pixel = self.render(
            vector(
                f'<group>{fill("#f00", "M8,0h2v10h-2z")}{clip}{fill("#0f0", "M0,0h7v10h-7z")}</group>'
                + fill("#00f", "M0,8h10v2h-10z")
            )
        )

        self.assertEqual((pixel(2, 5), pixel(6, 5), pixel(9, 5)), (GREEN, CLEAR, RED))
        self.assertEqual(pixel(6, 9), BLUE)

    def test_intersects_clip_paths(self):
        pixel = self.render(
            vector(
                '<clip-path android:pathData="M0,0h6v10h-6z"/>'
                '<clip-path android:pathData="M4,0h6v10h-6z"/>' + fill("#f00")
            )
        )

        self.assertEqual((pixel(2, 5), pixel(5, 5), pixel(8, 5)), (CLEAR, RED, CLEAR))

    # Gradients

    def test_draws_linear_gradient(self):
        pixel = self.render(
            vector(
                path(
                    "",
                    body=gradient(
                        'android:startX="0" android:startY="0" android:endX="10" android:endY="0" '
                        'android:startColor="#f00" android:centerColor="#0f0" android:endColor="#00f"'
                    ),
                )
            ),
            size=100,
        )

        self.assert_color(pixel(0, 50), RED, delta=6)
        self.assert_color(pixel(50, 50), GREEN, delta=6)
        self.assert_color(pixel(99, 50), BLUE, delta=6)

    def test_draws_gradient_items_with_tile_mode(self):
        pixel = self.render(
            vector(
                path(
                    "",
                    body=gradient(
                        'android:startX="0" android:startY="0" android:endX="5" android:endY="0" '
                        'android:tileMode="repeat"',
                        '<item android:offset="0" android:color="#f00"/>'
                        '<item android:offset="1" android:color="#00f"/>',
                    ),
                )
            ),
            size=100,
        )

        self.assert_color(pixel(1, 50), RED, delta=10)
        self.assert_color(pixel(51, 50), RED, delta=10)

    def test_draws_radial_gradient(self):
        pixel = self.render(
            vector(
                path(
                    "",
                    body=gradient(
                        'android:type="radial" android:centerX="5" android:centerY="5" '
                        'android:gradientRadius="5" android:startColor="#f00" android:endColor="#00f"'
                    ),
                )
            ),
            size=100,
        )

        self.assert_color(pixel(50, 50), RED, delta=8)
        self.assert_color(pixel(0, 0), BLUE)

    def test_approximates_sweep_gradient_clockwise_from_the_right(self):
        sweep = gradient(
            'android:type="sweep" android:centerX="5" android:centerY="5" '
            'android:startColor="#f00" android:centerColor="#0f0" android:endColor="#00f"'
        )

        pixel = self.render(vector(path("", body=sweep)), size=100)

        self.assert_color(pixel(95, 52), RED, delta=12)
        self.assert_color(pixel(50, 95), (128, 128, 0, 255), delta=8)
        self.assert_color(pixel(5, 50), GREEN, delta=8)
        self.assert_color(pixel(95, 47), BLUE, delta=12)

    def test_reads_gradient_from_color_file(self):
        self.write(
            self.res / "color/fade.xml",
            f'<gradient {NAMESPACES} android:endX="10" android:startColor="#f00" android:endColor="@color/end"/>',
        )
        self.colors('<color name="end">#00f</color>')

        pixel = self.render(vector(fill("@color/fade")), size=100)

        self.assert_color(pixel(0, 50), RED, delta=6)
        self.assert_color(pixel(99, 50), BLUE, delta=6)

    def test_tints_gradient(self):
        body = gradient('android:endX="10" android:startColor="#00ff0000" android:endColor="#f00"')

        pixel = self.render(vector(path("", body=body), 'android:tint="#00f"'), size=100)

        self.assert_color(pixel(99, 50), BLUE, delta=4)
        self.assert_color(pixel(50, 50), (0, 0, 255, 128), delta=4)

    # Color references

    def assert_fill(self, color, expected):
        self.assert_color(self.render(vector(fill(color)))(5, 5), expected)

    def test_uses_light_unqualified_color(self):
        self.colors('<color name="brand">#00f</color>', folder="values-night")
        self.colors('<color name="brand">#f00</color>')

        self.assert_fill("@color/brand", RED)

    def test_reads_color_item(self):
        self.colors('<item name="brand" type="color">#f00</item>')

        self.assert_fill("@color/brand", RED)

    def test_prefers_same_source_set_then_module_then_other_modules(self):
        other = self.root / "aaa/src/main/res"
        debug = self.root / "app/src/debug/res"
        self.colors('<color name="a">#00f</color><color name="b">#00f</color><color name="c">#00f</color>', other)
        self.colors('<color name="a">#0f0</color><color name="b">#0f0</color>', debug)
        self.colors('<color name="a">#f00</color>')

        self.assert_fill("@color/a", RED)
        self.assert_fill("@color/b", GREEN)
        self.assert_fill("@color/c", BLUE)

    def test_ignores_build_output(self):
        self.colors('<color name="a">#f00</color>', self.root / "app/build/intermediates/res")

        self.assert_fill("@color/a", GRAY)

    def test_follows_references(self):
        self.colors(
            '<color name="a">@color/b</color><color name="b">@color/c</color><color name="c">#f00</color>'
        )

        self.assert_fill("@color/a", RED)

    def test_stops_at_reference_cycle(self):
        self.colors('<color name="a">@color/b</color><color name="b">@color/a</color>')

        self.assert_fill("@color/a", GRAY)

    def test_uses_default_item_of_color_state_list(self):
        self.colors('<color name="brand">#f00</color>')
        self.write(
            self.res / "color/button.xml",
            f'<selector {NAMESPACES}><item android:state_enabled="false" android:color="#00f"/>'
            '<item android:alpha="0.5" android:color="@color/brand"/></selector>',
        )

        self.assert_fill("@color/button", (255, 0, 0, 128))

    def test_reads_framework_colors(self):
        self.assert_fill("@android:color/black", (0, 0, 0, 255))
        self.assert_fill("@android:color/white", (255, 255, 255, 255))
        self.assert_fill("@android:color/transparent", CLEAR)

    def test_draws_theme_and_unknown_colors_gray(self):
        for color in (
            "?attr/colorPrimary",
            "?colorPrimary",
            "?android:attr/textColor",
            "@color/missing",
            "@android:color/holo_red_dark",
            "red",
            "#12345",
        ):
            with self.subTest(color):
                self.assert_fill(color, GRAY)

    def test_skips_broken_values_file(self):
        self.write(self.res / "values/broken.xml", "<resources>")
        self.colors('<color name="a">#f00</color>')

        self.assert_fill("@color/a", RED)

    # Animated vectors

    def animated(self, attributes="", body=""):
        return f"<animated-vector {NAMESPACES} {attributes}>{body}</animated-vector>"

    def test_draws_inline_vector_of_animated_vector(self):
        inline = (
            '<aapt:attr name="android:drawable"><vector android:width="10dp" android:height="10dp" '
            f'android:viewportWidth="10" android:viewportHeight="10">{fill("#f00")}</vector></aapt:attr>'
        )

        self.assertEqual(self.render(self.animated(body=inline))(5, 5), RED)

    def test_draws_referenced_vector_of_animated_vector(self):
        reference = 'android:drawable="@drawable/still"'
        other = self.root / "other/src/main/res/drawable-anydpi/still.xml"

        self.write(other, vector(fill("#00f")))
        self.assertEqual(self.render(self.animated(reference))(5, 5), BLUE)

        self.write(self.res / "drawable/still.xml", vector(fill("#f00")))
        self.assertEqual(self.render(self.animated(reference))(5, 5), RED)

    def test_rejects_animated_vector_without_a_vector(self):
        self.assert_fails(self.write(self.icon, self.animated()))
        self.assert_fails(self.write(self.icon, self.animated('android:drawable="@drawable/missing"')))
        self.assert_fails(self.write(self.icon, self.animated('android:drawable="@drawable/icon"')))


if __name__ == "__main__":
    unittest.main()
