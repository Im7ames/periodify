const button = document.querySelector('#scrape');
const status = document.querySelector('#status');

button.addEventListener('click', async () => {
  button.disabled = true;
  status.textContent = '';
  try {
    const [tab] = await chrome.tabs.query({active: true, currentWindow: true});
    const url = tab?.url ? new URL(tab.url) : null;
    const section = url?.pathname.toLowerCase().slice(1);
    if (url?.origin !== 'https://www.bromcomvle.com' ||
        !['timetable', 'homework'].includes(section) || tab.id == null) {
      status.textContent = 'Sign in to Bromcom and open the timetable or homework page first.';
      return;
    }
    const [capture] = await chrome.scripting.executeScript({
      target: {tabId: tab.id},
      func: readPeriodifyTable,
      args: [section],
    });
    if (!capture?.result) {
      status.textContent = 'Wait for the table to load, then try again.';
      return;
    }
    const raw = JSON.stringify({format: 'periodify-bromcom', version: 1, section, html: capture.result});
    if (new Blob([raw]).size > 2000000) {
      status.textContent = 'This capture is too large. Try a smaller date range in Bromcom.';
      return;
    }
    const file = URL.createObjectURL(new Blob([raw], {type: 'application/json'}));
    const link = document.createElement('a');
    link.href = file;
    link.download = `periodify-${section}.json`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(file), 2000);
    status.textContent = 'Capture downloaded. Import it in Periodify, then remove the file if you no longer need it.';
  } catch {
    status.textContent = 'Could not read this tab. Open the Bromcom table and try again.';
  } finally {
    button.disabled = false;
  }
});
