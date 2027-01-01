from datetime import date, datetime
from pathlib import Path
import sys
import xml.etree.ElementTree as ET
import zipfile

from openpyxl import Workbook


ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "Tests" / "CrewbaseTests" / "Fixtures"
HEADERS = ["Name", "IG", "Email", "Phone", "Style", "Priority", "Last contacted"]
MAIN_NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
REL_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"


def write_book(filename, headers, rows):
    workbook = Workbook()
    workbook.properties.creator = "Crewbase Test Fixtures"
    workbook.properties.lastModifiedBy = "Crewbase Test Fixtures"
    sheet = workbook.active
    sheet.title = "Contacts"
    sheet.append(headers)
    for row in rows:
        sheet.append(row)
    path = FIXTURES / filename
    workbook.save(str(path))
    return path


def write_sample_crew_book():
    workbook = Workbook()
    workbook.properties.creator = "Crewbase Test Fixtures"
    workbook.properties.lastModifiedBy = "Crewbase Test Fixtures"
    workbook.properties.title = "Sample Crew Test Workbook"
    sheet = workbook.active
    sheet.title = "Contacts"
    sheet.merge_cells("A1:G1")
    sheet["A1"] = "Sample Crew"
    sheet.append(HEADERS)

    contacts = [
        ["Alex Rivera", "https://www.instagram.com/alex.rivera.example", None, None, "Outdoor", "High", datetime(2026, 12, 22)],
        ["Sam Okafor", "https://www.instagram.com/sam.okafor.example", None, None, "Photography", "High", datetime(2026, 12, 20)],
        ["Jordan Lee", "https://www.instagram.com/jordan.lee.example", None, None, "Bike", "High", None],
        ["Priya Shah", "https://www.instagram.com/priya.shah.example", None, None, "Sports", "Medium", datetime(2026, 12, 17)],
        ["Tom Becker", "https://www.instagram.com/tom.becker.example", None, None, "Sports", "Medium", datetime(2026, 12, 16)],
        ["Mia Novak", "https://www.instagram.com/mia.novak.example", None, None, "Outdoor", "Medium", None],
        [None, None, None, None, None, "Low", None],
    ]
    for row in contacts:
        sheet.append(row)

    sheet.freeze_panes = "A3"
    sheet.row_dimensions[1].height = 36
    for row in range(2, 10):
        sheet.row_dimensions[row].height = 22.5
    for column, width in {
        "A": 27.38,
        "B": 34.88,
        "C": 28.88,
        "D": 17,
        "E": 27.63,
        "F": 17,
        "G": 17.63,
    }.items():
        sheet.column_dimensions[column].width = width
    for row in range(3, 10):
        for column in ("B", "C", "D"):
            sheet[f"{column}{row}"].number_format = "@"
        sheet[f"G{row}"].number_format = "d mmm yyyy"

    path = FIXTURES / "Sample Crew.xlsx"
    workbook.save(str(path))
    return path


def mark_date1904(path):
    temporary = path.with_suffix(".tmp.xlsx")
    with zipfile.ZipFile(str(path), "r") as source, zipfile.ZipFile(str(temporary), "w", zipfile.ZIP_DEFLATED) as target:
        for item in source.infolist():
            data = source.read(item.filename)
            if item.filename == "xl/workbook.xml":
                text = data.decode("utf-8")
                text = text.replace("<workbookPr", '<workbookPr date1904="1"', 1)
                data = text.encode("utf-8")
            target.writestr(item, data)
    temporary.replace(path)


def mark_inline_strings(path):
    temporary = path.with_suffix(".tmp.xlsx")
    ET.register_namespace("", MAIN_NS)
    with zipfile.ZipFile(str(path), "r") as source:
        shared = ET.fromstring(source.read("xl/sharedStrings.xml"))
        strings = [
            "".join(node.text or "" for node in item.findall(f".//{{{MAIN_NS}}}t"))
            for item in shared.findall(f"{{{MAIN_NS}}}si")
        ]
        with zipfile.ZipFile(str(temporary), "w", zipfile.ZIP_DEFLATED) as target:
            for item in source.infolist():
                data = source.read(item.filename)
                if item.filename == "xl/worksheets/sheet1.xml":
                    worksheet = ET.fromstring(data)
                    for cell in worksheet.findall(f".//{{{MAIN_NS}}}c"):
                        if cell.get("t") != "s":
                            continue
                        shared_value = cell.find(f"{{{MAIN_NS}}}v")
                        if shared_value is None or not shared_value.text:
                            continue
                        shared_index = int(shared_value.text)
                        cell.remove(shared_value)
                        cell.set("t", "inlineStr")
                        inline = ET.SubElement(cell, f"{{{MAIN_NS}}}is")
                        ET.SubElement(inline, f"{{{MAIN_NS}}}t").text = strings[shared_index]
                    data = ET.tostring(worksheet, encoding="utf-8", xml_declaration=True)
                target.writestr(item, data)
    temporary.replace(path)

def mark_rich_text_and_string_cell(path):
    temporary = path.with_suffix(".tmp.xlsx")
    ET.register_namespace("", MAIN_NS)
    with zipfile.ZipFile(str(path), "r") as source:
        shared = ET.fromstring(source.read("xl/sharedStrings.xml"))
        for item in shared.findall(f"{{{MAIN_NS}}}si"):
            value = "".join(node.text or "" for node in item.findall(f".//{{{MAIN_NS}}}t"))
            if value != "Rich Text":
                continue
            item.clear()
            first_run = ET.SubElement(item, f"{{{MAIN_NS}}}r")
            first_text = ET.SubElement(first_run, f"{{{MAIN_NS}}}t")
            first_text.set("{http://www.w3.org/XML/1998/namespace}space", "preserve")
            first_text.text = "Rich "
            second_run = ET.SubElement(item, f"{{{MAIN_NS}}}r")
            ET.SubElement(second_run, f"{{{MAIN_NS}}}t").text = "Text"

        with zipfile.ZipFile(str(temporary), "w", zipfile.ZIP_DEFLATED) as target:
            for entry in source.infolist():
                data = source.read(entry.filename)
                if entry.filename == "xl/sharedStrings.xml":
                    data = ET.tostring(shared, encoding="utf-8", xml_declaration=True)
                elif entry.filename == "xl/worksheets/sheet1.xml":
                    worksheet = ET.fromstring(data)
                    priority = worksheet.find(f".//{{{MAIN_NS}}}c[@r='F2']")
                    if priority is not None:
                        priority.set("t", "str")
                        value = priority.find(f"{{{MAIN_NS}}}v")
                        if value is None:
                            value = ET.SubElement(priority, f"{{{MAIN_NS}}}v")
                        value.text = "High"
                    data = ET.tostring(worksheet, encoding="utf-8", xml_declaration=True)
                target.writestr(entry, data)
    temporary.replace(path)


def write_package(filename, entries):
    path = FIXTURES / filename
    with zipfile.ZipFile(str(path), "w", zipfile.ZIP_DEFLATED) as package:
        for name, content in entries.items():
            package.writestr(name, content)


def main():
    FIXTURES.mkdir(parents=True, exist_ok=True)
    write_sample_crew_book()
    write_book(
        "reordered_columns.xlsx",
        ["Priority", "Name", "Last contacted", "Style", "IG"],
        [["High", "Reordered", "2026-12-22", "Bike", "@ride.name"]],
    )
    write_book("missing_optional.xlsx", ["Name", "Priority"], [["Minimal", "Low"]])
    write_book("missing_name.xlsx", ["IG", "Email"], [["@nobody", "none@example.com"]])
    write_book(
        "multi_style.xlsx",
        HEADERS,
        [["Multi Style Crew", "", "", "", "Outdoor, Bike; Social", "High", ""]],
    )

    date1904 = write_book(
        "date1904.xlsx",
        HEADERS,
        [["Epoch Contact", "", "", "", "Other", "High", (date(2026, 12, 22) - date(1904, 1, 1)).days]],
    )
    mark_date1904(date1904)
    write_book(
        "text_dates.xlsx",
        HEADERS,
        [
            ["British Date", "", "", "", "Outdoor", "High", "22 Dec 2026"],
            ["ISO Date", "", "", "", "Sports", "Low", "2026-12-20"],
        ],
    )
    inline_strings = write_book("inline_strings.xlsx", HEADERS, [["Inline", "@inline.person", "", "", "Social", "Medium", ""]])
    mark_inline_strings(inline_strings)
    rich_text = write_book("rich_text_runs.xlsx", HEADERS, [["Rich Text", "", "", "", "Other", "High", ""]])
    mark_rich_text_and_string_cell(rich_text)
    write_book(
        "duplicate_names.xlsx",
        HEADERS,
        [
            ["Same Name", "", "", "", "Bike", "High", ""],
            [" same name ", "", "", "", "Bike", "Low", ""],
        ],
    )
    write_book("unknown_style.xlsx", HEADERS, [["Unknown Style", "", "", "", "Underwater", "Low", ""]])
    write_book("blank_priority.xlsx", HEADERS, [["Default Priority", "", "", "", "Outdoor", "", ""]])
    (FIXTURES / "invalid_archive.xlsx").write_bytes(b"not a ZIP archive")
    write_package("missing_workbook.xlsx", {
        "xl/_rels/workbook.xml.rels": "<Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'/>",
    })
    write_package("missing_sheet_relationship.xlsx", {
        "xl/workbook.xml": (
            f"<workbook xmlns='{MAIN_NS}'><sheets><sheet name='Contacts' sheetId='1'/></sheets></workbook>"
        ),
        "xl/_rels/workbook.xml.rels": "<Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'/>",
    })
    write_package("invalid_sheet_relationship.xlsx", {
        "xl/workbook.xml": (
            f"<workbook xmlns='{MAIN_NS}' xmlns:r='{REL_NS}'>"
            "<sheets><sheet name='Contacts' sheetId='1' r:id='rId1'/></sheets></workbook>"
        ),
        "xl/_rels/workbook.xml.rels": (
            "<Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'>"
            "<Relationship Id='rId1' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles' Target='styles.xml'/>"
            "</Relationships>"
        ),
    })


if __name__ == "__main__":
    if sys.argv[1:] == ["--multi-style"]:
        FIXTURES.mkdir(parents=True, exist_ok=True)
        write_book(
            "multi_style.xlsx",
            HEADERS,
            [["Multi Style Crew", "", "", "", "Outdoor, Bike; Social", "High", ""]],
        )
    else:
        main()
