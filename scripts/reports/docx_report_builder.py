import os
import re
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

def set_table_borders(table, color="CCCCCC"):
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

class DocxReportBuilder:
    def __init__(self, logo_path=None):
        self.doc = docx.Document()
        self.logo_path = logo_path
        for section in self.doc.sections:
            section.top_margin = Inches(1.0)
            section.bottom_margin = Inches(1.0)
            section.left_margin = Inches(1.0)
            section.right_margin = Inches(1.0)

    def add_cover(self, title, subtitle, app_name, author, nim, institution, year):
        # Spacing
        p_space = self.doc.add_paragraph()
        p_space.paragraph_format.space_before = Pt(20)

        # Main Title
        p_title = self.doc.add_paragraph()
        p_title.alignment = WD_ALIGN_PARAGRAPH.CENTER
        run = p_title.add_run(app_name.upper())
        run.bold = True
        run.font.name = 'Calibri'
        run.font.size = Pt(28)
        run.font.color.rgb = RGBColor(24, 43, 73) # Navy

        # Subtitle
        p_sub = self.doc.add_paragraph()
        p_sub.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_sub.paragraph_format.space_after = Pt(20)
        run_sub = p_sub.add_run(subtitle.upper())
        run_sub.bold = True
        run_sub.font.name = 'Calibri'
        run_sub.font.size = Pt(14)
        run_sub.font.color.rgb = RGBColor(43, 76, 126)

        p_desc = self.doc.add_paragraph()
        p_desc.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_desc.paragraph_format.space_after = Pt(24)
        run_desc = p_desc.add_run("LAPORAN PROYEK PENGEMBANGAN APLIKASI MOBILE\nFlutter • Supabase • PostgreSQL")
        run_desc.font.name = 'Calibri'
        run_desc.font.size = Pt(12)
        run_desc.font.color.rgb = RGBColor(90, 105, 120)

        # Logo
        if self.logo_path and os.path.exists(self.logo_path):
            p_logo = self.doc.add_paragraph()
            p_logo.alignment = WD_ALIGN_PARAGRAPH.CENTER
            p_logo.paragraph_format.space_before = Pt(12)
            p_logo.paragraph_format.space_after = Pt(36)
            p_logo.add_run().add_picture(self.logo_path, width=Inches(2.5))

        # Metadata
        p_meta = self.doc.add_paragraph()
        p_meta.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_meta.paragraph_format.space_before = Pt(30)
        p_meta.paragraph_format.line_spacing = 1.3
        
        runs = [
            ("Disusun oleh:\n", False, 11, RGBColor(90, 105, 120)),
            (f"{author}\n", True, 13, RGBColor(24, 43, 73)),
            (f"NIM {nim}\n\n", False, 11, RGBColor(60, 60, 60)),
            ("Program Studi Sistem Informasi\n", True, 12, RGBColor(43, 76, 126)),
            (f"{institution}\n", True, 12, RGBColor(24, 43, 73)),
            (f"{year}", False, 11, RGBColor(90, 105, 120)),
        ]
        for text, bold, size, color in runs:
            r = p_meta.add_run(text)
            r.bold = bold
            r.font.name = 'Calibri'
            r.font.size = Pt(size)
            r.font.color.rgb = color

        self.doc.add_page_break()

    def add_h1(self, text):
        p = self.doc.add_paragraph()
        p.paragraph_format.space_before = Pt(18)
        p.paragraph_format.space_after = Pt(8)
        p.paragraph_format.keep_with_next = True
        run = p.add_run(text)
        run.bold = True
        run.font.name = 'Calibri'
        run.font.size = Pt(16)
        run.font.color.rgb = RGBColor(24, 43, 73)

    def add_h2(self, text):
        p = self.doc.add_paragraph()
        p.paragraph_format.space_before = Pt(13)
        p.paragraph_format.space_after = Pt(5)
        p.paragraph_format.keep_with_next = True
        run = p.add_run(text)
        run.bold = True
        run.font.name = 'Calibri'
        run.font.size = Pt(13)
        run.font.color.rgb = RGBColor(43, 76, 126)

    def add_h3(self, text):
        p = self.doc.add_paragraph()
        p.paragraph_format.space_before = Pt(10)
        p.paragraph_format.space_after = Pt(3)
        p.paragraph_format.keep_with_next = True
        run = p.add_run(text)
        run.bold = True
        run.font.name = 'Calibri'
        run.font.size = Pt(11.5)
        run.font.color.rgb = RGBColor(60, 60, 60)

    def add_p(self, text):
        p = self.doc.add_paragraph()
        p.paragraph_format.space_before = Pt(2)
        p.paragraph_format.space_after = Pt(5)
        p.paragraph_format.line_spacing = 1.15
        self._add_formatted_runs(p, text)

    def add_bullet(self, text):
        p = self.doc.add_paragraph(style='List Bullet')
        p.paragraph_format.space_before = Pt(1.5)
        p.paragraph_format.space_after = Pt(1.5)
        p.paragraph_format.line_spacing = 1.15
        self._add_formatted_runs(p, text)

    def add_number(self, text):
        p = self.doc.add_paragraph(style='List Number')
        p.paragraph_format.space_before = Pt(1.5)
        p.paragraph_format.space_after = Pt(1.5)
        p.paragraph_format.line_spacing = 1.15
        self._add_formatted_runs(p, text)

    def add_callout(self, text):
        tbl = self.doc.add_table(rows=1, cols=1)
        tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
        cell = tbl.cell(0, 0)
        set_cell_background(cell, "F0F4F8")
        set_cell_margins(cell, top=80, bottom=80, left=140, right=140)
        cell.text = ""
        p = cell.paragraphs[0]
        p.paragraph_format.space_before = Pt(2)
        p.paragraph_format.space_after = Pt(2)
        p.paragraph_format.line_spacing = 1.15
        self._add_formatted_runs(p, text)
        p_after = self.doc.add_paragraph()
        p_after.paragraph_format.space_before = Pt(2)
        p_after.paragraph_format.space_after = Pt(2)

    def add_code(self, code_text):
        tbl = self.doc.add_table(rows=1, cols=1)
        tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
        cell = tbl.cell(0, 0)
        set_cell_background(cell, "F4F5F7")
        set_cell_margins(cell, top=100, bottom=100, left=140, right=140)
        cell.text = ""
        p = cell.paragraphs[0]
        p.paragraph_format.space_before = Pt(2)
        p.paragraph_format.space_after = Pt(2)
        p.paragraph_format.line_spacing = 1.0
        run = p.add_run(code_text.strip())
        run.font.name = 'Consolas'
        run.font.size = Pt(9.5)
        run.font.color.rgb = RGBColor(30, 30, 30)
        p_after = self.doc.add_paragraph()
        p_after.paragraph_format.space_before = Pt(3)
        p_after.paragraph_format.space_after = Pt(3)

    def add_table(self, headers, rows):
        tbl = self.doc.add_table(rows=len(rows)+1, cols=len(headers))
        tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
        set_table_borders(tbl)

        # Header
        hdr_row = tbl.rows[0]
        for col_idx, h_text in enumerate(headers):
            cell = hdr_row.cells[col_idx]
            set_cell_background(cell, "2B4C7E")
            set_cell_margins(cell, top=80, bottom=80, left=100, right=100)
            cell.text = ""
            p = cell.paragraphs[0]
            p.paragraph_format.space_before = Pt(3)
            p.paragraph_format.space_after = Pt(3)
            p.paragraph_format.line_spacing = 1.05
            run = p.add_run(h_text)
            run.bold = True
            run.font.name = 'Calibri'
            run.font.size = Pt(10)
            run.font.color.rgb = RGBColor(255, 255, 255)

        # Rows
        for r_idx, r_data in enumerate(rows):
            row_obj = tbl.rows[r_idx+1]
            bg_color = "F9FBFD" if r_idx % 2 == 0 else "FFFFFF"
            for col_idx in range(len(headers)):
                cell = row_obj.cells[col_idx]
                set_cell_background(cell, bg_color)
                set_cell_margins(cell, top=70, bottom=70, left=100, right=100)
                cell.text = ""
                p = cell.paragraphs[0]
                p.paragraph_format.space_before = Pt(2.5)
                p.paragraph_format.space_after = Pt(2.5)
                p.paragraph_format.line_spacing = 1.05
                val = r_data[col_idx] if col_idx < len(r_data) else ""
                self._add_formatted_runs(p, val, default_font_size=9.5)

        p_after = self.doc.add_paragraph()
        p_after.paragraph_format.space_before = Pt(4)
        p_after.paragraph_format.space_after = Pt(4)

    def _add_formatted_runs(self, paragraph, text, default_font_size=11):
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

    def save(self, output_path):
        self.doc.save(output_path)
        print(f"Saved: {output_path} ({os.path.getsize(output_path)} bytes)")

print("DocxReportBuilder ready.")
