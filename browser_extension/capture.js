function readPeriodifyTable(expectedSection) {
  const {origin, pathname} = window.location;
  if (origin !== 'https://www.bromcomvle.com') return '';
  if (expectedSection && pathname.toLowerCase() !== '/' + expectedSection) return '';
  const cleanup = (element) => {
    element.querySelectorAll('script, style, iframe, input, textarea, svg, img, object')
      .forEach(node => node.remove());
    for (const node of [element, ...element.querySelectorAll('*')]) {
      for (const attribute of [...node.attributes]) {
        if (!['id', 'class', 'value', 'selected', 'colspan', 'rowspan', 'data-periodify-color']
            .includes(attribute.name)) node.removeAttribute(attribute.name);
      }
    }
    return element.outerHTML;
  };
  if (pathname.toLowerCase() === '/homework') {
    const processing = document.querySelector('#HomeworkTable_processing');
    if (processing && getComputedStyle(processing).display !== 'none' &&
        getComputedStyle(processing).visibility !== 'hidden') return '';
    const homework = document.querySelector('#HomeworkTable');
    return homework ? cleanup(homework.cloneNode(true)) : '';
  }
  if (pathname.toLowerCase() !== '/timetable') return '';
  const table = document.querySelector('table#Timetable');
  const select = document.querySelector('#WeekStartDate');
  if (!table || !select || document.querySelector('#loading')?.offsetParent) return '';
  const copy = select.cloneNode(true);
  [...copy.options].forEach(o => {o.removeAttribute('selected'); if(o.value === select.value) o.setAttribute('selected', 'selected');});
  const schedule = table.cloneNode(true);
  const copiedCells = schedule.querySelectorAll('tbody td');
  const accent = color => {
    const match = /^rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([.\d]+))?\)$/.exec(color);
    if (!match || (match[4] && Number(match[4]) < 0.2)) return null;
    const channels = match.slice(1, 4).map(Number);
    if (Math.max(...channels) - Math.min(...channels) < 18) return null;
    return '#' + channels.map(n => n.toString(16).padStart(2, '0')).join('');
  };
  table.querySelectorAll('tbody td').forEach((cell, index) => {
    const subject = cell.querySelector('.sp-text');
    if (!subject) return;
    const nodes = [cell, ...cell.querySelectorAll('*')];
    const backgrounds = nodes.map(el => accent(getComputedStyle(el).backgroundColor));
    const color = backgrounds.find(Boolean) || accent(getComputedStyle(subject).color);
    if (color) copiedCells[index].dataset.periodifyColor = color;
  });
  return cleanup(schedule) + cleanup(copy);
}
