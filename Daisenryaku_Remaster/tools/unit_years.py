#!/usr/bin/env python3
"""Adds an in-service "year" to every unit that does not have one yet
(ships and naval aircraft got theirs from naval_units.py). Used by the
Skirmish era filter. Generic infantry gets an early year so every era can
field it. Idempotent; run from the tools folder:
    python3 unit_years.py
"""
import json, os

PATH = os.path.join(os.path.dirname(__file__), "..", "Data", "units.json")

YEARS = {
    # USA
    "US Army Rifle Squad": 1960, "Army Rangers": 1975, "M2 Bradley": 1981, "Stryker ICV": 2002, "M1127 Stryker RV": 2002,
    "M977 HEMTT": 1982, "M1A2 Abrams": 1992, "M60A3 Patton": 1978, "M1A2 SEPv3": 2020, "M109 Paladin": 1994,
    "M142 HIMARS": 2005, "M1097 Avenger": 1989, "MIM-104 Patriot": 1984, "AH-64 Apache": 1986, "AH-1Z Viper": 2010,
    "UH-60M Black Hawk": 2007, "CH-47F Chinook": 2007, "OH-58D Kiowa Warrior": 1985, "F-16 Fighting Falcon": 1978,
    "F-22 Raptor": 2005, "F-15E Strike Eagle": 1988, "A-10 Thunderbolt II": 1977, "F-35A Lightning II": 2016,
    "B-52H Stratofortress": 1961, "B-1B Lancer": 1986, "KC-130J Hercules": 2004, "KC-46 Pegasus": 2019,
    # Russia
    "Motor Rifle Squad": 1960, "VDV Paratroopers": 1960, "BMP-3": 1987, "BTR-90": 2008, "BRDM-2": 1963,
    "KamAZ-5350 Supply": 2003, "T-80": 1976, "T-72B3M": 2017, "T-90M Proryv": 2020, "T-14 Armata": 2026,
    "2S19 Msta": 1989, "BM-30 Smerch": 1989, "Tornado-S": 2019, "2K22 Tunguska": 1982, "S-400 Triumf": 2007,
    "Mi-28": 2009, "Ka-52 Alligator": 2011, "Mi-8AMTSh Terminator": 2010, "Mi-26 Halo": 1983, "Ka-226 Recon": 2015,
    "Su-27": 1985, "Su-35S": 2014, "Su-34 Fullback": 2014, "Su-25SM": 2009, "Su-57 Felon": 2020,
    "Tu-22M3 Backfire": 1983, "Tu-160 Blackjack": 1987, "Il-78M Midas": 1987,
    # Germany
    "Panzergrenadier Squad": 1960, "KSK Commandos": 1997, "Puma IFV": 2015, "Boxer APC": 2011, "Fennek": 2003,
    "Rheinmetall HX Supply": 2005, "Leopard 2A7": 2014, "Leopard 1A5": 1987, "Leopard 2A8": 2026, "PzH 2000": 1998,
    "MARS II": 2014, "Gepard": 1976, "IRIS-T SLM": 2022, "Tiger UHT": 2005, "NH90 TTH": 2007, "CH-53G": 1973,
    "H145M LUH": 2015, "Eurofighter Typhoon": 2003, "Tornado IDS": 1981, "F-35A (Luftwaffe)": 2027, "A400M Atlas": 2013,
    # UK
    "British Infantry Section": 1960, "SAS Patrol": 1960, "Warrior IFV": 1988, "Ajax": 2025, "Jackal": 2008,
    "MAN SV Supply": 2007, "Challenger 3": 2027, "Challenger 2": 1998, "AS90": 1993, "M270A2 MLRS": 2023,
    "Stormer HVM": 1997, "Sky Sabre": 2021, "Apache AH1": 2001, "Wildcat AH1": 2014, "Merlin HC4": 2018,
    "Chinook HC6": 2014, "Gazelle AH1": 1974, "Typhoon FGR4": 2007, "F-35B Lightning II": 2018, "Tornado GR4": 1998,
    "Voyager KC2": 2011,
    # China
    "PLA Infantry Squad": 1960, "PLA Marines": 1980, "ZBD-04A": 2011, "ZBL-08": 2009, "CSK-181 Mengshi": 2015,
    "Shaanxi SX2190 Supply": 2007, "ZTZ-99A": 2011, "Type 96B": 2016, "Type 15 Light Tank": 2018, "PLZ-05": 2008,
    "PHL-16": 2019, "PCH-191": 2019, "PGZ-09": 2009, "HQ-9": 1997, "Z-10": 2012, "Z-19": 2012, "Z-20": 2019,
    "Z-8G": 2018, "Z-11WB": 2016, "J-10C": 2018, "J-20 Mighty Dragon": 2017, "J-16": 2014, "H-6K": 2011, "YY-20A": 2022,
    # Japan
    "JGSDF Rifle Squad": 1960, "Special Forces Group": 2004, "Type 89 IFV": 1989, "Type 96 APC": 1996,
    "Type 87 RCV": 1987, "Type 73 Heavy Truck": 1973, "Type 10": 2012, "Type 74": 1975, "Type 16 MCV": 2016,
    "Type 99 SPH": 1999, "JGSDF MLRS": 1992, "Type 87 SPAAG": 1987, "Type 03 Chu-SAM": 2003, "AH-64DJP": 2006,
    "AH-1S Cobra": 1979, "UH-60JA": 1997, "CH-47JA": 1995, "OH-1 Ninja": 2000, "F-2": 2000, "F-15J Eagle": 1981,
    "F-35A (JASDF)": 2018, "KC-46A (JASDF)": 2021,
    # France
    "Chasseurs Squad": 1960, "Legion Etrangere Section": 1960, "VBCI": 2008, "VAB": 1976, "VBL": 1990,
    "TRM 10000 Supply": 1985, "Leclerc XLR": 2024, "AMX-30B2": 1982, "AMX-10 RC": 1981, "CAESAR": 2008, "LRU": 2014,
    "Crotale NG": 1990, "SAMP/T Mamba": 2010, "Tigre HAD": 2013, "SA342 Gazelle": 1973, "NH90 Caiman": 2012,
    "AS555 Fennec": 1990, "Rafale F4": 2023, "Mirage 2000D": 1993, "A330 Phenix": 2018,
    # Poland
    "Polish Rifle Squad": 1960, "GROM Operators": 1990, "Borsuk IFV": 2025, "Rosomak APC": 2004, "BRDM-2M-98": 1998,
    "Jelcz 662 Supply": 2008, "K2PL": 2026, "PT-91 Twardy": 1995, "Abrams SEPv3 PL": 2025, "AHS Krab": 2008,
    "K239 Chunmoo": 2023, "Homar-A": 2026, "Poprad SHORAD": 2019, "Wisla Patriot": 2023, "Mi-24W Hind": 1980,
    "AH-64E Guardian": 2028, "W-3 Sokol": 1987, "SW-4 Puszczyk": 2010, "FA-50PL": 2023, "F-16C Jastrzab": 2006,
    "F-35A Husarz": 2026,
    # Ukraine
    "ZSU Mechanized Squad": 1992, "SSO Special Ops Team": 2016, "BMP-2": 1980, "BTR-4 Bucephalus": 2014,
    "Kozak-2": 2015, "KrAZ-6322 Supply": 1994, "T-64BV": 1985, "T-72AMT": 2018, "T-84 Oplot": 2001,
    "2S22 Bohdana": 2022, "BM-21 Grad": 1963, "HIMARS (ZSU)": 2022, "Buk-M1": 1983, "S-300PS": 1985,
    "Mi-24P": 1981, "Mi-8MSB-V": 2014, "Mi-2MSB": 2016, "Su-25 Grach": 1981, "MiG-29MU2": 2020, "F-16AM": 2024,
    # Israel
    "Golani Squad": 1960, "Sayeret Matkal": 1960, "Namer APC": 2008, "Eitan AFV": 2023, "Ze'ev Recon": 2021,
    "Actros Supply Truck": 1996, "Merkava Mk4": 2004, "Magach 6": 1980, "Merkava Mk5 Barak": 2023,
    "M109 Doher": 1990, "PULS": 2023, "Iron Dome Battery": 2011, "David's Sling": 2017, "AH-64 Saraf": 2005,
    "UH-60 Yanshuf": 1994, "CH-53 Yasur": 1969, "Bell 206 Saifan": 1971, "F-15I Ra'am": 1998, "F-16I Sufa": 2004,
    "F-35I Adir": 2017, "KC-707 Re'em": 1988,
    # Iran
    "Artesh Rifle Squad": 1960, "IRGC Takavar": 1985, "Boraq IFV": 2008, "Rakhsh APC": 2016, "Safir jeep": 2006,
    "Zafar Supply Truck": 2000, "Karrar": 2017, "Zulfiqar": 1997, "Raad-2": 1997, "Fajr-5": 1990,
    "Bavar-373": 2019, "Herz-9 SHORAD": 2015, "AH-1J Cobra": 1974, "Bell 214 Isfahan": 1975, "Shahed 285": 2009,
    "F-14A Tomcat": 1974, "F-4E Phantom II": 1971, "Kowsar": 2018, "Boeing 707 Tanker (IRIAF)": 1975,
    # Belarus
    "Belarusian Rifle Squad": 1992, "38th Air Assault Brigade": 1992, "BTR-82A": 2013, "Cayman Armored Car": 2014,
    "MAZ-6317 Supply": 1995, "T-72B3": 2013, "T-72BM": 1985, "Polonez MLRS": 2016, "2S5 Giatsint": 1978,
    "Tor-M2": 2016, "Buk-MB3K": 2021, "Mi-35M": 2005, "Mi-8MTV-5": 2010, "Su-30SM": 2012, "MiG-29BM": 2004,
    "Yak-130": 2010,
    # North Korea
    "KPA Rifle Squad": 1960, "KPA Storm Corps": 1970, "VTT-323": 1973, "M-2010 APC": 2010, "KPA BRDM-2": 1970,
    "Sungri-58 Supply": 1958, "Pokpung-ho": 2002, "Chonma-ho": 1980, "Chonma-20": 2020, "Koksan M1989": 1989,
    "KN-25 MLRS": 2019, "Pongae-5 SAM": 2017, "M1992 SPAAG": 1992, "Mi-24D Hind": 1973, "KPA Mi-8T": 1970,
    "KPA MD 500": 1985, "MiG-29 Fulcrum": 1983, "MiG-21bis": 1972, "Su-25K": 1987, "Il-28 Beagle": 1950,
}


def main():
    with open(PATH, encoding="utf-8") as f:
        data = json.load(f)
    units = data["units"]
    missing = []
    for name, u in units.items():
        if "year" in u:
            continue
        if name in YEARS:
            u["year"] = YEARS[name]
        else:
            missing.append(name)
    note = "year: the year the unit (or this variant) entered service. The Skirmish era filter only lets players build units from that year or earlier."
    if note not in data["_notes"]:
        data["_notes"].append(note)
    with open(PATH, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    print("units", len(units), "missing", missing)


if __name__ == "__main__":
    main()
