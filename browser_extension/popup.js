const button = document.querySelector('#scrape');
const autoButton = document.querySelector('#auto-homework');
const status = document.querySelector('#status');

function download(section, html) {
  const raw = JSON.stringify({format: 'periodify-bromcom', version: 1, section, html});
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
  status.textContent = 'Capture downloaded. Import it in Periodify.';
}

button.addEventListener('click', async () => {
  button.disabled = autoButton.disabled = true;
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
    const target = {tabId: tab.id};
    if (section === 'homework') {
      await chrome.scripting.executeScript({target, files: ['capture.js', 'homework.js']});
    }
    const [capture] = await chrome.scripting.executeScript(section === 'homework' ? {
      target,
      func: () => readPeriodifyHomework(readPeriodifyTable, false),
    } : {
      target,
      func: readPeriodifyTable,
      args: [section],
    });
    if (!capture?.result) {
      status.textContent = 'Wait for the table to load, then try again.';
      return;
    }
    download(section, capture.result);
  } catch {
    status.textContent = 'Could not read this tab. Open the Bromcom table and try again.';
  } finally {
    button.disabled = autoButton.disabled = false;
  }
});

autoButton.addEventListener('click', async () => {
  button.disabled = autoButton.disabled = true;
  status.textContent = 'Refreshing homework…';
  try {
    const allowed = await chrome.permissions.request({origins: ['https://www.bromcomvle.com/*']});
    if (!allowed) {
      status.textContent = 'Allow Bromcom access for Auto scrape, or use Scrape in your Bromcom tab.';
      return;
    }
    const result = await chrome.runtime.sendMessage({action: 'autoHomework'});
    if (result?.source) download('homework', result.source);
    else if (result?.status === 'signIn') {
      status.textContent = 'Sign in to Bromcom in this browser, then try Auto scrape again.';
    } else {
      status.textContent = 'Could not refresh homework. Try again or scrape the open Bromcom table.';
    }
  } catch {
    status.textContent = 'Could not refresh homework. Try again.';
  } finally {
    button.disabled = autoButton.disabled = false;
  }
});
