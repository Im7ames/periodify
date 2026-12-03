async function readPeriodifyHomework(capture) {
  const deadline = Date.now() + 16000;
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

  async function page(previous) {
    while (Date.now() < deadline) {
      if (location.origin !== 'https://www.bromcomvle.com' ||
          location.pathname.toLowerCase() !== '/homework') return '';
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

  let html = await page();
  if (!html) return '';
  let back = button('first') ?? button('previous');
  for (let steps = 0; back && !disabled(back); steps++) {
    if (steps >= 50) return '';
    html = await move(back, html);
    if (!html) return '';
    back = button('first') ?? button('previous');
  }
  const first = new DOMParser().parseFromString(html, 'text/html');
  const combined = first.querySelector('#HomeworkTable');
  const body = combined?.tBodies[0];
  if (!body) return '';
  let size = html.length;
  const visited = new Set([pageNumber()]);
  for (let next = button('next'); next && !disabled(next); next = button('next')) {
    if (visited.size >= 50) return '';
    const control = next.querySelector('button, a') ?? next;
    if (disabled(control)) break;
    html = await move(next, html);
    if (!html || visited.has(pageNumber())) return '';
    visited.add(pageNumber());
    size += html.length;
    if (size > 2000000) return '';
    const rows = new DOMParser().parseFromString(html, 'text/html')
      .querySelectorAll('#HomeworkTable tbody tr');
    for (const row of rows) body.append(row);
  }
  return combined.outerHTML;
}
