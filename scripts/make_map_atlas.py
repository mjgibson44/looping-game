#!/usr/bin/env python3
"""Builds Map Pin's atlas (continent maps and the places to find) from Natural Earth.

Natural Earth (naturalearthdata.com) is public domain. Download these GeoJSON files from
https://github.com/nvkelso/natural-earth-vector/tree/master/geojson into one folder:

    ne_50m_land, ne_50m_admin_0_countries, ne_50m_admin_1_states_provinces,
    ne_10m_populated_places_simple

then run (needs `pip install shapely`):

    python3 scripts/make_map_atlas.py <that folder>

It writes the same data for iOS and Android:
    LoopingGame/Games/MapPin/MapPinAtlas.swift
    android/core/src/main/kotlin/com/mgibson/loopinggame/games/mappin/MapPinAtlas.kt

Each continent is drawn in a Lambert azimuthal equal-area projection centred on it, cut to a
rectangle. Shapes are stored already projected, as 0...1 coordinates across the rectangle (x right,
y down), packed as little-endian UInt16 pairs (0...65535) in base64. Places are one line each:
`band<TAB>name<TAB>hint<TAB>lat<TAB>lon<TAB>x<TAB>y<TAB>shape shape ...` (a region's outline rings,
empty for a city). Bands: 1 well-known countries and regions, 2 the rest, 3 to 6 cities from the
best known to the most obscure.
"""

import base64
import json
import math
import os
import struct
import sys

from shapely.geometry import Polygon, MultiPolygon, box, shape
from shapely.ops import transform, unary_union

R_KM = 6371.0088

# id, name, centre lon/lat, width and height in km.
CONTINENTS = [
    ("europe", "Europe", 14.0, 53.0, 5000, 4400),
    ("africa", "Africa", 17.0, 1.0, 8300, 8300),
    ("asia", "Asia", 88.0, 33.0, 10600, 8400),
    ("northAmerica", "North America", -98.0, 42.0, 9000, 7600),
    ("southAmerica", "South America", -60.0, -22.0, 5700, 8000),
    ("oceania", "Oceania", 146.0, -27.0, 7000, 5600),
]

# Bands 1 and 2: countries, plus states and provinces where a continent has few countries.
# (name as shown, Natural Earth admin-0 NAME_EN or "admin1:<country>:<name>")
REGIONS = {
    "europe": (
        ["United Kingdom", "France", "Germany", "Spain", "Italy", "Portugal", "Poland", "Ukraine",
         "Sweden", "Norway", "Finland", "Greece", "Ireland", "Iceland", "Romania"],
        ["Netherlands", "Belgium", "Switzerland", "Austria", "Czech Republic", "Hungary", "Denmark",
         "Belarus", "Bulgaria", "Serbia", "Croatia", "Slovakia", "Lithuania", "Latvia", "Estonia",
         "Bosnia and Herzegovina", "Albania", "Moldova", "Slovenia", "North Macedonia", "Montenegro"],
    ),
    "africa": (
        ["Egypt", "Nigeria", "South Africa", "Kenya", "Ethiopia", "Morocco", "Algeria", "Madagascar",
         "Democratic Republic of the Congo", "Libya", "Sudan", "Ghana", "Tanzania", "Angola",
         "Somalia", "Mali"],
        ["Tunisia", "Senegal", "Ivory Coast", "Cameroon", "Uganda", "Zimbabwe", "Zambia", "Mozambique",
         "Namibia", "Botswana", "Niger", "Chad", "Mauritania", "South Sudan", "Central African Republic",
         "Gabon", "Guinea", "Burkina Faso", "Malawi", "Rwanda", "Eritrea", "Liberia", "Sierra Leone",
         "Benin", "Togo", "Republic of the Congo"],
    ),
    "asia": (
        ["People's Republic of China", "India", "Japan", "Indonesia", "Saudi Arabia", "Iran", "Turkey",
         "Thailand", "Vietnam", "Pakistan", "Mongolia", "Kazakhstan", "Philippines", "South Korea",
         "Afghanistan", "Iraq"],
        ["Myanmar", "Malaysia", "Bangladesh", "Nepal", "Sri Lanka", "North Korea", "Cambodia", "Laos",
         "Syria", "Yemen", "Oman", "Uzbekistan", "Turkmenistan", "Kyrgyzstan", "Tajikistan", "Jordan",
         "Israel", "United Arab Emirates", "Taiwan", "Bhutan", "Georgia", "Azerbaijan", "Kuwait", "Qatar"],
    ),
    "northAmerica": (
        ["Mexico", "Cuba", "admin1:USA:Alaska", "admin1:USA:California", "admin1:USA:Texas",
         "admin1:USA:Florida", "admin1:USA:New York", "admin1:CAN:Québec", "admin1:CAN:Ontario",
         "admin1:CAN:British Columbia", "admin1:USA:Washington", "admin1:CAN:Nunavut"],
        ["Panama", "Costa Rica", "Honduras", "Nicaragua", "Guatemala", "Jamaica", "Haiti",
         "Dominican Republic", "Belize", "El Salvador", "admin1:USA:Oregon", "admin1:USA:Nevada",
         "admin1:USA:Arizona", "admin1:USA:Colorado", "admin1:USA:Montana", "admin1:USA:Utah",
         "admin1:USA:New Mexico", "admin1:USA:Illinois", "admin1:USA:Michigan", "admin1:USA:Louisiana",
         "admin1:USA:Ohio", "admin1:USA:Pennsylvania", "admin1:USA:Maine", "admin1:USA:Minnesota",
         "admin1:USA:Kansas", "admin1:USA:Tennessee", "admin1:CAN:Alberta", "admin1:CAN:Manitoba",
         "admin1:CAN:Saskatchewan", "admin1:CAN:Nova Scotia", "admin1:CAN:Newfoundland and Labrador",
         "admin1:CAN:Yukon"],
    ),
    "southAmerica": (
        ["Brazil", "Argentina", "Chile", "Peru", "Colombia", "Venezuela", "Bolivia", "Ecuador",
         "Uruguay", "Paraguay"],
        ["Guyana", "Suriname", "Falkland Islands", "admin1:BRA:Amazonas", "admin1:BRA:Bahia",
         "admin1:BRA:Rio Grande do Sul", "admin1:BRA:Mato Grosso", "admin1:BRA:Pará",
         "admin1:BRA:Minas Gerais", "admin1:BRA:São Paulo", "admin1:BRA:Rio de Janeiro",
         "admin1:BRA:Paraná", "admin1:BRA:Ceará", "admin1:BRA:Goiás"],
    ),
    "oceania": (
        ["New Zealand", "Papua New Guinea", "admin1:AUS:Tasmania", "admin1:AUS:Queensland",
         "admin1:AUS:Western Australia", "admin1:AUS:New South Wales", "admin1:AUS:Victoria",
         "admin1:AUS:Northern Territory", "admin1:AUS:South Australia"],
        ["Solomon Islands", "Vanuatu", "New Caledonia", "East Timor", "admin1:AUS:Tasmania",
         "admin1:AUS:Victoria", "admin1:AUS:South Australia", "admin1:AUS:Northern Territory",
         "admin1:AUS:New South Wales", "Papua New Guinea", "New Zealand"],
    ),
}

DISPLAY_NAMES = {
    "People's Republic of China": "China",
    "Democratic Republic of the Congo": "DR Congo",
    "Republic of the Congo": "Congo",
    "Central African Republic": "Central African Rep.",
    "United States of America": "United States",
    "Bosnia and Herzegovina": "Bosnia",
    "Czech Republic": "Czechia",
    "United Arab Emirates": "UAE",
    "Newfoundland and Labrador": "Newfoundland",
    "Québec": "Quebec",
    "Washington": "Washington State",
    "The Bahamas": "Bahamas",
    "The Gambia": "Gambia",
    "Hong Kong S.A.R.": "China",
    "Macau S.A.R": "China",
}

# Countries whose cities are hinted by state or province, not the country.
BY_STATE = {"USA", "CAN", "AUS", "BRA", "CHN", "IND", "RUS"}

# City bands 3...6: how many of a continent's best-known cities go in each.
CITY_BANDS = [16, 26, 40, 60]


def lookup_continent(country_continent, a3, lon):
    if a3 == "RUS":
        return "europe" if lon < 50 else "asia"
    return {
        "Europe": "europe", "Africa": "africa", "Asia": "asia", "North America": "northAmerica",
        "South America": "southAmerica", "Oceania": "oceania",
    }.get(country_continent)


class Projection:
    """Lambert azimuthal equal-area on the unit sphere, then scaled to the 0...1 rectangle."""

    def __init__(self, lon0, lat0, width_km, height_km):
        self.lon0, self.lat0 = math.radians(lon0), math.radians(lat0)
        self.w, self.h = width_km / R_KM, height_km / R_KM

    def raw(self, lon, lat):
        lam, phi = math.radians(lon) - self.lon0, math.radians(lat)
        k = math.sqrt(2 / max(1e-12, 1 + math.sin(self.lat0) * math.sin(phi)
                              + math.cos(self.lat0) * math.cos(phi) * math.cos(lam)))
        x = k * math.cos(phi) * math.sin(lam)
        y = k * (math.cos(self.lat0) * math.sin(phi) - math.sin(self.lat0) * math.cos(phi) * math.cos(lam))
        return x, y

    def unit(self, lon, lat):
        x, y = self.raw(lon, lat)
        return x / self.w + 0.5, 0.5 - y / self.h

    def visible(self, lon, lat):
        """On the near side of the globe."""
        lam, phi = math.radians(lon) - self.lon0, math.radians(lat)
        return math.sin(self.lat0) * math.sin(phi) + math.cos(self.lat0) * math.cos(phi) * math.cos(lam) > -0.2


def project_geom(geom, proj):
    """Projects to 0...1 units. Only the half of the globe facing the centre is kept (90 degrees of
    longitude either side), so no shape wraps round behind it."""
    lon0 = math.degrees(proj.lon0)
    geom = geom.intersection(box(lon0 - 90, -85, lon0 + 90, 85))
    if geom.is_empty:
        return None
    polys = []
    for poly in getattr(geom, "geoms", [geom]):
        if poly.geom_type != "Polygon":
            continue
        polys.append(Polygon([proj.unit(lon, lat) for lon, lat in poly.exterior.coords]))
    return MultiPolygon(polys) if polys else None


def rings(geom, tolerance, min_area):
    """Outer rings of the simplified shape, each at least 4 points."""
    out = []
    if geom is None or geom.is_empty:
        return out
    geom = geom.simplify(tolerance, preserve_topology=True)
    for poly in getattr(geom, "geoms", [geom]):
        if poly.geom_type != "Polygon" or poly.area < min_area:
            continue
        coords = list(poly.exterior.coords)[:-1]
        if len(coords) >= 3:
            out.append(coords)
    return out


def pack(ring):
    data = b"".join(struct.pack("<HH", round(min(1, max(0, x)) * 65535), round(min(1, max(0, y)) * 65535))
                    for x, y in ring)
    return base64.b64encode(data).decode()


def main(folder):
    load = lambda name: json.load(open(os.path.join(folder, name + ".geojson")))
    land = unary_union([shape(f["geometry"]).buffer(0) for f in load("ne_50m_land")["features"]])
    countries = load("ne_50m_admin_0_countries")["features"]
    states = load("ne_50m_admin_1_states_provinces")["features"]
    places = load("ne_10m_populated_places_simple")["features"]
    by_name = {f["properties"]["NAME_EN"]: f for f in countries}
    continent_of_a3 = {f["properties"]["ADM0_A3"]: f["properties"]["CONTINENT"] for f in countries}
    continent_of_a3.update({"HKG": "Asia", "MAC": "Asia"})

    out = []
    for cid, name, lon0, lat0, wkm, hkm in CONTINENTS:
        proj = Projection(lon0, lat0, wkm, hkm)
        tol = 1.0 / 420  # about 1pt on a phone-width map
        frame = box(0, 0, 1, 1)
        # Land: project in pieces small enough that the far-side test is fair.
        land_parts = []
        for poly in land.geoms:
            # Densify a little so long straight edges bend with the projection.
            poly = poly.segmentize(1.0)
            p = project_geom(poly, proj)
            if p is not None:
                land_parts.append(p.buffer(0).intersection(frame))
        land_rings = rings(unary_union(land_parts), tol, (tol * 2) ** 2)
        aspect = wkm / hkm

        lines = []

        def add(band, display, hint, lat, lon, geom=None):
            x, y = proj.unit(lon, lat)
            if not (0.03 <= x <= 0.97 and 0.03 <= y <= 0.97):
                return False
            shapes = ""
            if geom is not None:
                g = project_geom(geom.segmentize(0.5), proj)
                if g is None:
                    return False
                g = g.buffer(0).intersection(frame)
                rs = rings(g, tol * 0.7, (tol * 0.5) ** 2)
                if not rs:
                    print("  no outline for", display, file=sys.stderr)
                    return False
                shapes = " ".join(pack(r) for r in rs)
            lines.append("\t".join([str(band), display, hint or "", f"{lat:.4f}", f"{lon:.4f}",
                                    f"{x:.5f}", f"{y:.5f}", shapes]))
            return True

        for band, names in ((1, REGIONS[cid][0]), (2, REGIONS[cid][1])):
            for key in names:
                if key.startswith("admin1:"):
                    _, a3, sname = key.split(":", 2)
                    f = next(f for f in states if f["properties"]["adm0_a3"] == a3 and f["properties"]["name"] == sname)
                    p = f["properties"]
                    lat, lon = p["latitude"], p["longitude"]
                    display = DISPLAY_NAMES.get(sname, sname)
                else:
                    f = by_name[key]
                    p = f["properties"]
                    lat, lon = p["LABEL_Y"], p["LABEL_X"]
                    display = DISPLAY_NAMES.get(key, key)
                geom = shape(f["geometry"]).buffer(0)
                if not add(band, display, None, lat, lon, geom):
                    print(f"  {cid}: left out region {display}", file=sys.stderr)

        # Cities, best known first: capitals count triple.
        cities = []
        for f in places:
            p = f["properties"]
            a3 = p["adm0_a3"]
            cont = lookup_continent(continent_of_a3.get(a3), a3, p["longitude"])
            if cont != cid or p["scalerank"] > 7 or p["pop_max"] < 40000:
                continue
            weight = p["pop_max"] * (3 if p["featurecla"].startswith("Admin-0 capital") else 1)
            weight /= (1 + 0.25 * p["scalerank"])
            country = DISPLAY_NAMES.get(p["adm0name"], p["adm0name"])
            state = p["adm1name"] if a3 in BY_STATE else None
            # A state named like its city ("Volgograd, Volgograd") says nothing: name the country.
            hint = state if state and state != p["name"] else country
            if hint == p["name"]:
                # A city state (Singapore).
                hint = country if country != p["name"] else ""
            cities.append((weight, p["name"], hint, p["latitude"], p["longitude"]))
        cities.sort(key=lambda c: -c[0])
        seen = set()
        unique = []
        for c in cities:
            key = (c[1], c[2])
            if key in seen or c[1] in ("Cranbourne",):
                continue
            seen.add(key)
            unique.append(c)
        # Inside the window only.
        unique = [c for c in unique if 0.03 <= proj.unit(c[4], c[3])[0] <= 0.97 and 0.03 <= proj.unit(c[4], c[3])[1] <= 0.97]
        sizes = CITY_BANDS
        if len(unique) < sum(sizes):
            # Fewer cities: split them into four bands of the same proportions.
            scale = len(unique) / sum(sizes)
            sizes = [max(4, int(s * scale)) for s in sizes]
        start = 0
        for band, size in zip(range(3, 7), sizes):
            for c in unique[start:start + size]:
                add(band, c[1], c[2], c[3], c[4])
            start += size

        land_strings = [pack(r) for r in land_rings]
        places_text = "\n".join(lines)
        counts = [sum(1 for l in lines if l.startswith(f"{b}\t")) for b in range(1, 7)]
        print(f"{cid}: {len(land_rings)} land rings, {sum(len(r) for r in land_rings)} points, "
              f"bands {counts}, {len(places_text)} chars", file=sys.stderr)
        out.append((cid, name, lon0, lat0, wkm, hkm, land_strings, lines))

    write_swift(out)
    write_kotlin(out)


HEADER = ("Generated by scripts/make_map_atlas.py from Natural Earth (public domain). Do not edit by hand.")


def chunks(lines, limit=40000):
    """Splits the place lines into strings under the JVM's 64 KB constant limit."""
    out, cur, size = [], [], 0
    for line in lines:
        if size + len(line.encode()) > limit and cur:
            out.append("\n".join(cur))
            cur, size = [], 0
        cur.append(line)
        size += len(line.encode()) + 1
    if cur:
        out.append("\n".join(cur))
    return out


def swift_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\t", "\\t").replace("\n", "\\n") + '"'


def write_swift(data):
    root = os.path.join(os.path.dirname(__file__), "..")
    lines = [f"// {HEADER}", "", "import Foundation", "", "enum MapPinAtlas {",
             "    static let continents: [MapPinContinentData] = ["]
    for cid, name, lon0, lat0, wkm, hkm, land, places in data:
        lines.append(f"        MapPinContinentData(")
        lines.append(f"            id: {swift_string(cid)}, name: {swift_string(name)},")
        lines.append(f"            centerLon: {lon0}, centerLat: {lat0}, widthKm: {wkm}, heightKm: {hkm},")
        lines.append("            land: [")
        for s in land:
            lines.append(f"                {swift_string(s)},")
        lines.append("            ],")
        lines.append("            places: [")
        for s in chunks(places):
            lines.append(f"                {swift_string(s)},")
        lines.append("            ]")
        lines.append("        ),")
    lines += ["    ]", "}", ""]
    path = os.path.join(root, "LoopingGame/Games/MapPin/MapPinAtlas.swift")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write("\n".join(lines))


def kotlin_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$").replace("\t", "\\t").replace("\n", "\\n") + '"'


def write_kotlin(data):
    root = os.path.join(os.path.dirname(__file__), "..")
    lines = [f"// {HEADER}", "", "package com.mgibson.loopinggame.games.mappin", "", "object MapPinAtlas {"]
    # One function per continent keeps each method under the JVM's 64 KB limit.
    for cid, name, lon0, lat0, wkm, hkm, land, places in data:
        lines.append(f"    private fun {cid}() = MapPinContinentData(")
        lines.append(f"        id = {kotlin_string(cid)}, name = {kotlin_string(name)},")
        lines.append(f"        centerLon = {float(lon0)}, centerLat = {float(lat0)}, widthKm = {float(wkm)}, heightKm = {float(hkm)},")
        lines.append("        land = listOf(")
        for s in land:
            lines.append(f"            {kotlin_string(s)},")
        lines.append("        ),")
        lines.append("        places = listOf(")
        for s in chunks(places):
            lines.append(f"            {kotlin_string(s)},")
        lines.append("        ),")
        lines.append("    )")
        lines.append("")
    lines.append("    val continents: List<MapPinContinentData> by lazy {")
    lines.append("        listOf(" + ", ".join(f"{d[0]}()" for d in data) + ")")
    lines.append("    }")
    lines += ["}", ""]
    path = os.path.join(root, "android/core/src/main/kotlin/com/mgibson/loopinggame/games/mappin/MapPinAtlas.kt")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write("\n".join(lines))


if __name__ == "__main__":
    main(sys.argv[1])
