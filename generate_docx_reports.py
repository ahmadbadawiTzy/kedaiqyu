import re
import os
import docx
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_ALIGN_VERTICAL
from docx.oxml import OxmlElement
from docx.oxml.ns import qn

def set_cell_background(cell, fill_hex):
    tcPr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement('w:shd')
    shd.set(qn('w:val'), 'clear')
    shd.set(qn('w:color'), 'auto')
    shd.set(qn('w:fill'), fill_hex)
    tcPr.append(shd)

def set_cell_margins(cell, top=100, bottom=100, left=150, right=150):
    tcPr = cell._tc.get_or_add_tcPr()
    tcMar = OxmlElement('w:tcMar')
    for m, val in [('w:top', top), ('w:bottom', bottom), ('w:left', left), ('w:right', right)]:
        node = OxmlElement(m)
        node.set(qn('w:w'), str(val))
        node.set(qn('w:type'), 'dxa')
        tcMar.append(node)
    tcPr.append(tcMar)

def set_table_borders(table, color="D3D3D3"):
    tblPr = table._tbl.tblPr
    tblBorders = OxmlElement('w:tblBorders')
    for border_name in ['top', 'left', 'bottom', 'right', 'insideH']:
        border = OxmlElement(f'w:{border_name}')
        border.set(qn('w:val'), 'single')
        border.set(qn('w:sz'), '4')
        border.set(qn('w:space'), '0')
        border.set(qn('w:color'), color)
        tblBorders.append(border)
    border = OxmlElement('w:insideV')
    border.set(qn('w:val'), 'none')
    tblBorders.append(border)
    tblPr.append(tblBorders)

def add_formatted_runs(paragraph, text, default_font_size=11, is_code=False):
    if is_code:
        run = paragraph.add_run(text)
        run.font.name = 'Consolas'
        run.font.size = Pt(9.5)
        run.font.color.rgb = RGBColor(40, 40, 40)
        return

    pattern = re.compile(r'(\*\*[^*]+\*\*|\*[^*]+\*|`[^`]+`)')
    tokens = pattern.split(text)
    for token in tokens:
        if not token:
            continue
        if token.startswith('**') and token.endswith('**') and len(token) >= 4:
            run = paragraph.add_run(token[2:-2])
            run.bold = True
            run.font.name = 'Calibri'
            run.font.size = Pt(default_font_size)
        elif token.startswith('*') and token.endswith('*') and len(token) >= 2:
            run = paragraph.add_run(token[1:-1])
            run.italic = True
            run.font.name = 'Calibri'
            run.font.size = Pt(default_font_size)
        elif token.startswith('`') and token.endswith('`') and len(token) >= 2:
            run = paragraph.add_run(token[1:-1])
            run.font.name = 'Consolas'
            run.font.size = Pt(default_font_size - 1)
            run.font.color.rgb = RGBColor(180, 40, 40)
        else:
            run = paragraph.add_run(token)
            run.font.name = 'Calibri'
            run.font.size = Pt(default_font_size)

def convert_md_to_docx(md_path, docx_path, logo_path=None):
    doc = docx.Document()

    # Set page margins
    sections = doc.sections
    for section in sections:
        section.top_margin = Inches(1.0)
        section.bottom_margin = Inches(1.0)
        section.left_margin = Inches(1.0)
        section.right_margin = Inches(1.0)

    with open(md_path, 'r', encoding='utf-8') as f:
        lines = f.readlines()

    in_code_block = False
    code_lines = []
    in_table = False
    table_lines = []
    is_first_h1 = True

    def flush_table():
        nonlocal table_lines
        if not table_lines:
            return
        # Parse table lines
        rows = []
        for l in table_lines:
            cells = [c.strip() for c in l.strip().strip('|').split('|')]
            if all(re.match(r'^:?-+:?$', c) for c in cells if c):
                continue
            rows.append(cells)
        if not rows:
            table_lines = []
            return

        col_count = max(len(r) for r in rows)
        tbl = doc.add_table(rows=len(rows), cols=col_count)
        tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
        set_table_borders(tbl)

        for row_idx, r in enumerate(rows):
            is_header = (row_idx == 0)
            row_obj = tbl.rows[row_idx]
            for col_idx in range(col_count):
                cell = row_obj.cells[col_idx]
                cell_text = r[col_idx] if col_idx < len(r) else ""
                cell.text = ""
                p = cell.paragraphs[0]
                p.paragraph_format.space_before = Pt(3)
                p.paragraph_format.space_after = Pt(3)
                p.paragraph_format.line_spacing = 1.05
                set_cell_margins(cell, top=80, bottom=80, left=120, right=120)

                if is_header:
                    set_cell_background(cell, "2B4C7E")
                    add_formatted_runs(p, f"**{cell_text}**", default_font_size=10)
                    for run in p.runs:
                        run.font.color.rgb = RGBColor(255, 255, 255)
                else:
                    if row_idx % 2 == 1:
                        set_cell_background(cell, "F9FBFD")
                    else:
                        set_cell_background(cell, "FFFFFF")
                    add_formatted_runs(p, cell_text, default_font_size=10)

        p_after = doc.add_paragraph()
        p_after.paragraph_format.space_before = Pt(4)
        p_after.paragraph_format.space_after = Pt(4)
        table_lines = []

    def flush_code():
        nonlocal code_lines
        if not code_lines:
            return
        tbl = doc.add_table(rows=1, cols=1)
        tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
        cell = tbl.cell(0, 0)
        set_cell_background(cell, "F4F5F7")
        set_cell_margins(cell, top=120, bottom=120, left=180, right=180)
        cell.text = ""
        p = cell.paragraphs[0]
        p.paragraph_format.space_before = Pt(2)
        p.paragraph_format.space_after = Pt(2)
        p.paragraph_format.line_spacing = 1.0

        full_code = "\n".join(code_lines)
        add_formatted_runs(p, full_code, is_code=True)
        
        p_after = doc.add_paragraph()
        p_after.paragraph_format.space_before = Pt(4)
        p_after.paragraph_format.space_after = Pt(4)
        code_lines = []

    i = 0
    while i < len(lines):
        line = lines[i].rstrip('\r\n')

        # Code block toggle
        if line.strip().startswith('```'):
            if in_code_block:
                in_code_block = False
                flush_code()
            else:
                if in_table:
                    in_table = False
                    flush_table()
                in_code_block = True
                code_lines = []
            i += 1
            continue

        if in_code_block:
            code_lines.append(line)
            i += 1
            continue

        # Table handling
        if line.strip().startswith('|') and line.strip().endswith('|'):
            in_table = True
            table_lines.append(line)
            i += 1
            continue
        elif in_table:
            in_table = False
            flush_table()

        stripped = line.strip()

        # Empty line
        if not stripped:
            i += 1
            continue

        # Horizontal rule
        if stripped in ['---', '***', '___']:
            # divider / pagebreak if after cover
            p = doc.add_paragraph()
            p.paragraph_format.space_before = Pt(6)
            p.paragraph_format.space_after = Pt(6)
            i += 1
            continue

        # Headers
        if stripped.startswith('# '):
            title_text = stripped[2:].strip()
            p = doc.add_paragraph()
            p.paragraph_format.space_before = Pt(16)
            p.paragraph_format.space_after = Pt(8)
            p.paragraph_format.keep_with_next = True
            
            if is_first_h1:
                # Cover title
                is_first_h1 = False
                p.alignment = WD_ALIGN_PARAGRAPH.CENTER
                run = p.add_run(title_text)
                run.bold = True
                run.font.name = 'Calibri'
                run.font.size = Pt(24)
                run.font.color.rgb = RGBColor(24, 43, 73) # Navy

                # Insert logo if available right after first H1
                if logo_path and os.path.exists(logo_path):
                    logo_p = doc.add_paragraph()
                    logo_p.alignment = WD_ALIGN_PARAGRAPH.CENTER
                    logo_p.paragraph_format.space_before = Pt(16)
                    logo_p.paragraph_format.space_after = Pt(16)
                    logo_p.add_run().add_picture(logo_path, width=Inches(2.2))
            else:
                run = p.add_run(title_text)
                run.bold = True
                run.font.name = 'Calibri'
                run.font.size = Pt(16)
                run.font.color.rgb = RGBColor(24, 43, 73)
            i += 1
            continue

        if stripped.startswith('## '):
            p = doc.add_paragraph()
            p.paragraph_format.space_before = Pt(14)
            p.paragraph_format.space_after = Pt(6)
            p.paragraph_format.keep_with_next = True
            run = p.add_run(stripped[3:].strip())
            run.bold = True
            run.font.name = 'Calibri'
            run.font.size = Pt(13.5)
            run.font.color.rgb = RGBColor(43, 76, 126)
            i += 1
            continue

        if stripped.startswith('### '):
            p = doc.add_paragraph()
            p.paragraph_format.space_before = Pt(10)
            p.paragraph_format.space_after = Pt(4)
            p.paragraph_format.keep_with_next = True
            run = p.add_run(stripped[4:].strip())
            run.bold = True
            run.font.name = 'Calibri'
            run.font.size = Pt(12)
            run.font.color.rgb = RGBColor(60, 60, 60)
            i += 1
            continue

        if stripped.startswith('#### '):
            p = doc.add_paragraph()
            p.paragraph_format.space_before = Pt(8)
            p.paragraph_format.space_after = Pt(3)
            p.paragraph_format.keep_with_next = True
            run = p.add_run(stripped[5:].strip())
            run.bold = True
            run.font.name = 'Calibri'
            run.font.size = Pt(11)
            run.font.color.rgb = RGBColor(80, 80, 80)
            i += 1
            continue

        # Bullet list
        if stripped.startswith('- ') or stripped.startswith('* '):
            p = doc.add_paragraph(style='List Bullet')
            p.paragraph_format.space_before = Pt(2)
            p.paragraph_format.space_after = Pt(2)
            p.paragraph_format.line_spacing = 1.15
            add_formatted_runs(p, stripped[2:].strip())
            i += 1
            continue

        # Numbered list
        num_match = re.match(r'^(\d+)\.\s+(.*)', stripped)
        if num_match:
            p = doc.add_paragraph(style='List Number')
            p.paragraph_format.space_before = Pt(2)
            p.paragraph_format.space_after = Pt(2)
            p.paragraph_format.line_spacing = 1.15
            add_formatted_runs(p, num_match.group(2).strip())
            i += 1
            continue

        # Blockquote
        if stripped.startswith('> '):
            tbl = doc.add_table(rows=1, cols=1)
            tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
            cell = tbl.cell(0, 0)
            set_cell_background(cell, "F0F4F8")
            set_cell_margins(cell, top=80, bottom=80, left=140, right=140)
            cell.text = ""
            p = cell.paragraphs[0]
            p.paragraph_format.space_before = Pt(2)
            p.paragraph_format.space_after = Pt(2)
            p.paragraph_format.line_spacing = 1.15
            add_formatted_runs(p, stripped[2:].strip())
            i += 1
            continue

        # Normal paragraph
        p = doc.add_paragraph()
        p.paragraph_format.space_before = Pt(3)
        p.paragraph_format.space_after = Pt(5)
        p.paragraph_format.line_spacing = 1.15
        add_formatted_runs(p, stripped)
        i += 1

    if in_table:
        flush_table()
    if in_code_block:
        flush_code()

    doc.save(docx_path)
    print(f"Generated docx successfully: {docx_path} ({os.path.getsize(docx_path)} bytes)")

if __name__ == '__main__':
    logo = r'd:\project PML\kedaiqyu\template_assets\word\media\image1.png'
    
    # 1. Bab 1 s/d 3
    md1 = r'd:\project PML\kedaiqyu\LAPORAN_KEDAIQYU_BAB_1_SD_3.md'
    docx1 = r'd:\project PML\kedaiqyu\LAPORAN_KEDAIQYU_BAB_1_SD_3.docx'
    convert_md_to_docx(md1, docx1, logo_path=logo)
    
    # 2. Full report
    md2 = r'd:\project PML\kedaiqyu\LAPORAN_KEDAIQYU_FULL.md'
    docx2 = r'd:\project PML\kedaiqyu\LAPORAN_KEDAIQYU_FULL.docx'
    convert_md_to_docx(md2, docx2, logo_path=logo)
