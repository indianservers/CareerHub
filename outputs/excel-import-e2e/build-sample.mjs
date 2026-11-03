import fs from 'node:fs/promises';
import { Workbook, SpreadsheetFile } from '@oai/artifact-tool';
const book = Workbook.create();
const sheet = book.worksheets.add('Sheet1');
sheet.getRange('A1:D3').values = [
 ['Employer','Website','City','Internal Reference'],
 ['SYNTHETIC Excel Mapping E2E Alpha 1103','https://alpha-1103.example.test','Hyderabad','IGNORE-ALPHA'],
 ['SYNTHETIC Excel Mapping E2E Beta 1103','https://beta-1103.example.test','Bengaluru','IGNORE-BETA']
];
sheet.getRange('A1:D1').format.fill = '#153453';
sheet.getRange('A1:D1').format.font.color = '#FFFFFF';
sheet.getRange('A1:D1').format.font.bold = true;
sheet.getRange('A:D').format.columnWidth = 310;
sheet.freezePanes.freezeRows(1);
await book.recalculate();
const xlsx = await SpreadsheetFile.exportXlsx(book);
await xlsx.save('C:/Indian Servers/PlacementOfficer/outputs/excel-import-e2e/sample-company-import.xlsx');
const preview = await book.render({sheetName:'Sheet1',range:'A1:D3',scale:1,format:'png'});
await fs.writeFile('C:/Indian Servers/PlacementOfficer/outputs/excel-import-e2e/sample-preview.png',new Uint8Array(await preview.arrayBuffer()));
console.log('Sample workbook created: two synthetic companies, four custom headings.');
