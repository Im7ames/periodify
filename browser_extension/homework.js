async function readPeriodifyHomework(capture, allPages = true) {
  const deadline = Date.now() + 44000;
  const pause = () => new Promise(resolve => setTimeout(resolve, 200));
  const wrapper = () => document.querySelector('#HomeworkTable_wrapper');
  const pageNumber = () => wrapper()?.querySelector(
    '.paginate_button.current, .page-item.active, [aria-current="page"]',
  )?.textContent.trim();
  const button = (direction) => wrapper()?.querySelector(
    `#HomeworkTable_${direction}, .dt-paging-button.${direction}`,
  );
  const disabled = (button) => button.disabled ||
    button.getAttribute('aria-disabled') === 'true' ||
    Boolean(button.closest('.disabled'));
  const onHomework = () => location.origin === 'https://www.bromcomvle.com' &&
    location.pathname.toLowerCase() === '/homework';

  async function page(previous) {
    while (Date.now() < deadline) {
      if (!onHomework()) return '';
      const html = capture('homework');
      if (html && document.querySelector('#HomeworkTable tbody tr td') &&
          (!previous || (pageNumber() !== previous.number && html !== previous.html))) {
        return html;
      }
      await pause();
    }
    return '';
  }

  async function move(pager, html) {
    const number = pageNumber();
    if (!number) return '';
    (pager.querySelector('button, a') ?? pager).click();
    return page({number, html});
  }

  async function withInstructions(html) {
    const table = new DOMParser().parseFromString(html, 'text/html')
      .querySelector('#HomeworkTable');
    const live = document.querySelector('#HomeworkTable');
    const column = [...(live?.querySelectorAll('thead tr:last-child th') ?? [])].findIndex(header =>
      /^(view|viewsubmit|viewhomework|viewdetails)$/.test(header.textContent.toLowerCase().replace(/[^a-z]/g, ''))
    );
    if (column < 0 || !table?.tBodies[0]) return table;
    const copy = table.tBodies[0].rows;
    const rows = [...(live.tBodies[0]?.rows ?? [])];
    for (const [index, row] of rows.entries()) {
      if (!onHomework() || Date.now() >= deadline || visibleHomeworkDialog()) break;
      const cell = row.cells[column];
      if (!cell || !copy[index]) continue;
      const control = [...cell.querySelectorAll('a, button, [role="button"], .fa-pencil[onclick]')]
        .filter(viewControl);
      if (control.length !== 1) continue;
      control[0].click();
      const openedUntil = Math.min(Date.now() + 3000, deadline);
      let modal;
      let details;
      while (Date.now() < openedUntil && onHomework()) {
        modal = visibleHomeworkDialog();
        details = modal ? homeworkInstructions(modal) : null;
        if (details) break;
        await pause();
      }
      if (details?.description) copy[index].dataset.periodifyDescription = details.description;
      if (details?.set) copy[index].dataset.periodifySet = details.set;
      if (!modal) continue;
      const close = [...modal.querySelectorAll('button, a')].find(button =>
        /^close$/i.test((button.getAttribute('aria-label') || button.textContent).trim()) &&
        (button.type === 'button' || button.matches('[data-dismiss="modal"], [data-bs-dismiss="modal"]'))
      );
      if (!close) break;
      close.click();
      const closeUntil = Math.min(Date.now() + 1000, deadline);
      while (visibleHomeworkDialog() && Date.now() < closeUntil) await pause();
    }
    return table;
  }

  let html = await page();
  if (!html) return '';
  if (!allPages) return (await withInstructions(html))?.outerHTML ?? '';
  let back = button('first') ?? button('previous');
  for (let steps = 0; back && !disabled(back); steps++) {
    if (steps >= 50) return '';
    html = await move(back, html);
    if (!html) return '';
    back = button('first') ?? button('previous');
  }
  const combined = await withInstructions(html);
  const body = combined?.tBodies[0];
  if (!body) return '';
  let size = combined.outerHTML.length;
  const visited = new Set([pageNumber()]);
  for (let next = button('next'); next && !disabled(next); next = button('next')) {
    if (visited.size >= 50) return '';
    const control = next.querySelector('button, a') ?? next;
    if (disabled(control)) break;
    html = await move(next, html);
    if (!html || visited.has(pageNumber())) return '';
    visited.add(pageNumber());
    const nextPage = await withInstructions(html);
    if (!nextPage) return '';
    size += nextPage.outerHTML.length;
    if (size > 2000000) return '';
    for (const row of nextPage.querySelectorAll('tbody tr')) body.append(row);
  }
  return combined.outerHTML;
}

function viewControl(control) {
  if (control.type === 'submit' && control.form) return false;
  const href = control.getAttribute('href');
  if (href && !href.startsWith('#') && !/^javascript:\s*(?:void\(0\)|;?)\s*;?$/i.test(href)) return false;
  const names = [
    control.getAttribute('aria-label'), control.getAttribute('title'), control.textContent,
  ].filter(Boolean).map(name => name.trim());
  if (names.some(name => /hide|delete|send|upload|start\s+quiz|complete/i.test(name))) return false;
  const icon = '.fa-pencil, .fa-pencil-square-o, .fa-edit, .bi-pencil';
  return names.some(name => /^(?:view(?:\s+(?:homework|details|assignment))?|view\s*\/\s*submit|details)$/i.test(name)) ||
    control.matches(icon) || Boolean(control.querySelector(icon));
}

function visibleHomeworkDialog() {
  return [...document.querySelectorAll('.modal, [role="dialog"]')].find(modal =>
    modal.getClientRects().length > 0 && getComputedStyle(modal).visibility !== 'hidden'
  );
}

function homeworkInstructions(modal) {
  const label = [...modal.querySelectorAll('label, strong, b, dt, th, span, div, p')]
    .find(node => !node.children.length && /^description\s*:?$/i.test(node.textContent.trim()));
  if (!label) return null;
  const candidates = [label.nextElementSibling, label.parentElement, label.parentElement.nextElementSibling];
  const text = candidates.map(node => node?.innerText?.trim().replace(/^description\s*:\s*/i, '') ?? '')
    .find(value => value && !/^description\s*:?$/i.test(value) && !/submission type\s*:|submit file\(s\)/i.test(value));
  const description = text?.slice(0, 20000);
  const set = (modal.innerText || '').match(/\bSet\s*[-–:]\s*([A-Za-z]+\s+\d{1,2},?\s+\d{4})\b/i);
  const date = set ? new Date(set[1]) : null;
  const dateKey = date && !Number.isNaN(date.getTime())
    ? `${date.getDate()}/${date.getMonth() + 1}/${date.getFullYear()}`
    : null;
  return {description, set: dateKey};
}
