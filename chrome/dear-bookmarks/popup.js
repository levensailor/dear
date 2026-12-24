const button = document.getElementById('clip');
const statusEl = document.getElementById('status');

function setStatus(text, kind) {
  statusEl.textContent = text;
  statusEl.className = kind ? `status ${kind}` : 'status';
}

button.addEventListener('click', async () => {
  button.disabled = true;
  setStatus('Clipping…', '');
  try {
    const response = await chrome.runtime.sendMessage({ type: 'clipActiveTab' });
    if (response?.ok) {
      const label = response.selection ? 'Selection saved to Inbox.' : 'Saved to Inbox.';
      setStatus(label, 'ok');
    } else {
      setStatus(response?.error || 'Could not clip this page.', 'error');
    }
  } catch (error) {
    setStatus(error?.message || 'Could not clip this page.', 'error');
  } finally {
    button.disabled = false;
  }
});
