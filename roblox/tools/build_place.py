"""Pack a Rojo-style game folder into a .rbxlx place file you can double-click.

No Rojo needed: Studio opens the file directly. Mirrors default.project.json:
  src/shared -> ReplicatedStorage.Shared
  src/server -> ServerScriptService.Server
  src/client -> StarterPlayer.StarterPlayerScripts.Client
and the Rojo naming rules (*.server.luau = Script, *.client.luau = LocalScript,
other *.luau = ModuleScript). Adds a Baseplate and a SpawnLocation.

Run: python3 tools/build_place.py            (builds every game into places/)
"""
import itertools
import os
import sys
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAMES = {"skyward-seed": "SkywardSeed", "glow-garden": "GlowGarden"}
_ref = itertools.count(1)


def ref():
    return f"RBX{next(_ref):08X}"


def cdata(text):
    # "]]>" can't appear inside CDATA; split it across two sections.
    return "<![CDATA[" + text.replace("]]>", "]]]]><![CDATA[>") + "]]>"


def name_prop(name):
    return f'<string name="Name">{escape(name)}</string>'


def script_item(path):
    fname = os.path.basename(path)
    if fname.endswith(".server.luau"):
        cls, name = "Script", fname[: -len(".server.luau")]
    elif fname.endswith(".client.luau"):
        cls, name = "LocalScript", fname[: -len(".client.luau")]
    else:
        cls, name = "ModuleScript", fname[: -len(".luau")]
    with open(path, encoding="utf-8") as f:
        src = f.read()
    return (f'<Item class="{cls}" referent="{ref()}"><Properties>{name_prop(name)}'
            f'<ProtectedString name="Source">{cdata(src)}</ProtectedString></Properties></Item>')


def folder_item(name, directory):
    children = []
    for entry in sorted(os.listdir(directory)):
        full = os.path.join(directory, entry)
        if os.path.isdir(full):
            children.append(folder_item(entry, full))
        elif entry.endswith(".luau"):
            children.append(script_item(full))
    return (f'<Item class="Folder" referent="{ref()}"><Properties>{name_prop(name)}</Properties>'
            + "".join(children) + "</Item>")


def cframe(x, y, z):
    return (f'<CoordinateFrame name="CFrame"><X>{x}</X><Y>{y}</Y><Z>{z}</Z>'
            "<R00>1</R00><R01>0</R01><R02>0</R02><R10>0</R10><R11>1</R11><R12>0</R12>"
            "<R20>0</R20><R21>0</R21><R22>1</R22></CoordinateFrame>")


def part(cls, name, size, pos, color):
    sx, sy, sz = size
    return (f'<Item class="{cls}" referent="{ref()}"><Properties>{name_prop(name)}'
            '<bool name="Anchored">true</bool>'
            f"{cframe(*pos)}"
            f'<Vector3 name="size"><X>{sx}</X><Y>{sy}</Y><Z>{sz}</Z></Vector3>'
            f'<Color3uint8 name="Color3uint8">{color}</Color3uint8>'
            "</Properties></Item>")


def service(cls, inner=""):
    return f'<Item class="{cls}" referent="{ref()}"><Properties>{name_prop(cls)}</Properties>{inner}</Item>'


def build(game_dir, place_name):
    src = os.path.join(ROOT, game_dir, "src")
    grey, green = 0xFF000000 | (99 << 16) | (95 << 8) | 98, 0xFF000000 | (75 << 16) | (151 << 8) | 75
    workspace = service("Workspace",
                        part("Part", "Baseplate", (512, 20, 512), (0, -10, 0), grey)
                        + part("SpawnLocation", "SpawnLocation", (12, 1, 12), (0, 0.5, 20), green))
    body = "".join([
        workspace,
        service("ReplicatedStorage", folder_item("Shared", os.path.join(src, "shared"))),
        service("ServerScriptService", folder_item("Server", os.path.join(src, "server"))),
        service("StarterPlayer",
                f'<Item class="StarterPlayerScripts" referent="{ref()}"><Properties>{name_prop("StarterPlayerScripts")}</Properties>'
                + folder_item("Client", os.path.join(src, "client")) + "</Item>"),
    ])
    xml = ('<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
           'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
           'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">'
           + body + "</roblox>")
    out_dir = os.path.join(ROOT, "places")
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, f"{place_name}.rbxlx")
    with open(out, "w", encoding="utf-8") as f:
        f.write(xml)
    return out


if __name__ == "__main__":
    for game, place in GAMES.items():
        print("wrote", os.path.relpath(build(game, place), ROOT))
    sys.exit(0)
