'use strict';

const initialDiscussions = [
  {
    id: 1,
    title: '¿Cómo fortalecer la continuidad del cuidado entre turnos?',
    category: 'Calidad asistencial',
    excerpt: 'Estamos conversando sobre herramientas de comunicación estructurada y prácticas de equipo que ayudan a mejorar los pases de guardia.',
    author: 'Dra. Lucía Fernández',
    role: 'Medicina interna · hace 18 min',
    initials: 'LF',
    avatar: 'mint',
    replies: 12,
    likes: 8,
    featured: true
  },
  {
    id: 2,
    title: 'Lectura crítica de nuevas guías de prevención cardiovascular',
    category: 'Cardiología',
    excerpt: 'Intercambio académico sobre cómo evaluar la evidencia y conversar las actualizaciones de guías en sesiones clínicas.',
    author: 'Dr. Mateo Salas',
    role: 'Cardiología · hace 42 min',
    initials: 'MS',
    avatar: 'rose',
    replies: 7,
    likes: 5
  },
  {
    id: 3,
    title: 'Simulación de equipo: organización de una respuesta en urgencias',
    category: 'Urgencias',
    excerpt: '¿Qué aprendizajes se pueden extraer de los escenarios de simulación para coordinar mejor al equipo multidisciplinario?',
    author: 'Dra. Valentina Cruz',
    role: 'Medicina de urgencias · hace 1 h',
    initials: 'VC',
    avatar: 'blue',
    replies: 16,
    likes: 11
  },
  {
    id: 4,
    title: 'Club de revista: estrategias para revisar literatura clínica',
    category: 'Medicina interna',
    excerpt: 'Compartamos formatos y preguntas útiles para facilitar una discusión crítica, respetuosa y basada en evidencia.',
    author: 'Dr. Nicolás Herrera',
    role: 'Medicina interna · hace 2 h',
    initials: 'NH',
    avatar: 'gold',
    replies: 4,
    likes: 3
  }
];

const servicesElement = document.querySelector('#services');
const servicesMessage = document.querySelector('#services-message');
const refreshButton = document.querySelector('#refresh-services');
const discussionList = document.querySelector('#discussion-list');
const emptyState = document.querySelector('#empty-state');
const searchInput = document.querySelector('#search');
const topicDialog = document.querySelector('#topic-dialog');
const topicForm = document.querySelector('#topic-form');
const toast = document.querySelector('#toast');

let discussions = [...initialDiscussions];
let activeCategory = 'Todos';
let releaseVariant = 'v1';
let showSaved = false;
const savedDiscussionIds = new Set();
let toastTimeout;

function createTextElement(tag, text, className) {
  const element = document.createElement(tag);
  element.textContent = text;
  if (className) element.className = className;
  return element;
}

function renderDiscussion(discussion) {
  const card = document.createElement('article');
  card.className = 'discussion-card';

  const topline = document.createElement('div');
  topline.className = 'discussion-topline';
  topline.append(createTextElement('span', discussion.category, 'category-label'));
  if (discussion.featured) {
    topline.append(createTextElement('span', 'DEBATE DESTACADO', 'featured-label'));
  }
  card.append(topline);

  const title = createTextElement('h3', discussion.title, 'discussion-title');
  card.append(title);
  card.append(createTextElement('p', discussion.excerpt, 'discussion-excerpt'));

  const meta = document.createElement('div');
  meta.className = 'discussion-meta';
  const author = document.createElement('div');
  author.className = 'author';
  author.append(createTextElement('span', discussion.initials, `author-avatar ${discussion.avatar}`));
  const authorText = document.createElement('span');
  authorText.append(createTextElement('span', discussion.author));
  authorText.append(createTextElement('small', discussion.role));
  author.append(authorText);
  meta.append(author);

  const actions = document.createElement('div');
  actions.className = 'discussion-actions';
  if (releaseVariant === 'v2') {
    const saved = savedDiscussionIds.has(discussion.id);
    const saveButton = createTextElement('button', saved ? 'Guardado' : 'Guardar', 'save-discussion');
    saveButton.type = 'button';
    saveButton.setAttribute('aria-pressed', String(saved));
    saveButton.setAttribute('aria-label', `${saved ? 'Quitar de guardados' : 'Guardar'}: ${discussion.title}`);
    saveButton.addEventListener('click', () => {
      if (savedDiscussionIds.has(discussion.id)) {
        savedDiscussionIds.delete(discussion.id);
      } else {
        savedDiscussionIds.add(discussion.id);
      }
      renderDiscussions();
    });
    actions.append(saveButton);
  }
  const replies = createTextElement('span', `${discussion.replies} respuestas`, 'discussion-action');
  actions.append(replies);
  const likeButton = createTextElement('button', `♡ ${discussion.likes}`, 'discussion-action');
  likeButton.type = 'button';
  likeButton.setAttribute('aria-pressed', 'false');
  likeButton.setAttribute('aria-label', `Marcar interés en: ${discussion.title}`);
  likeButton.addEventListener('click', () => {
    const liked = likeButton.getAttribute('aria-pressed') === 'true';
    const likes = Number(likeButton.textContent.replace('♡ ', ''));
    likeButton.textContent = `${liked ? '♡' : '♥'} ${likes + (liked ? -1 : 1)}`;
    likeButton.setAttribute('aria-pressed', String(!liked));
    likeButton.classList.toggle('liked', !liked);
  });
  actions.append(likeButton);
  meta.append(actions);
  card.append(meta);

  return card;
}

function renderDiscussions() {
  const search = searchInput.value.trim().toLocaleLowerCase('es');
  const visible = discussions.filter((discussion) => {
    const matchesCategory = activeCategory === 'Todos' || discussion.category === activeCategory;
    const matchesSaved = !showSaved || savedDiscussionIds.has(discussion.id);
    const searchableText = `${discussion.title} ${discussion.excerpt} ${discussion.author} ${discussion.category}`.toLocaleLowerCase('es');
    return matchesCategory && matchesSaved && searchableText.includes(search);
  });

  discussionList.replaceChildren(...visible.map(renderDiscussion));
  emptyState.hidden = visible.length > 0;
  emptyState.textContent = showSaved && savedDiscussionIds.size === 0
    ? 'Todavía no guardaste debates. Usa “Guardar” en una conversación para encontrarla aquí.'
    : 'No encontramos debates con esos filtros. Prueba otra búsqueda o especialidad.';
}

function renderService(service, namespace) {
  const card = document.createElement('article');
  card.className = 'service-card';
  card.append(createTextElement('h3', service.name));

  const badges = document.createElement('div');
  badges.className = 'service-badges';
  const strategyClass = service.strategy === 'Canary' ? 'canary' : 'bluegreen';
  badges.append(createTextElement('span', service.strategy, `service-badge ${strategyClass}`));
  badges.append(createTextElement(
    'span',
    service.available ? 'Disponible' : 'No disponible',
    `service-badge ${service.available ? 'available' : 'unavailable'}`
  ));
  card.append(badges);
  card.append(createTextElement('p', service.role, 'service-role'));

  if (service.available) {
    card.append(createTextElement('p', `Versión: ${service.version}`, 'service-details'));
    card.append(createTextElement('p', `Pod: ${service.hostname}`, 'service-details'));
  } else {
    card.append(createTextElement('p', `Detalle: ${service.error}`, 'service-details'));
  }

  const command = `kubectl port-forward -n ${namespace} svc/${service.name} ${service.port}:80`;
  card.append(createTextElement('p', command, 'service-command'));
  return card;
}

function updateStrategyVersions(services) {
  const serviceByName = new Map(services.map((service) => [service.name, service]));
  const versionFor = (name) => {
    const service = serviceByName.get(name);
    if (!service) return 'Sin datos';
    return service.available ? service.version : 'No disponible';
  };
  const canaryStable = versionFor('radar-stable');
  const canaryPreview = versionFor('radar-canary-preview');
  const bluegreenActive = versionFor('radar-bluegreen');
  const bluegreenPreview = versionFor('radar-bluegreen-preview');

  document.querySelector('#canary-stable-version').textContent = canaryStable;
  document.querySelector('#canary-preview-version').textContent = canaryPreview;
  document.querySelector('#bluegreen-active-version').textContent = bluegreenActive;
  document.querySelector('#bluegreen-preview-version').textContent = bluegreenPreview;
  document.querySelector('#canary-summary').textContent =
    `Estable: ${canaryStable}. Candidata: ${canaryPreview}. El peso aumenta por etapas configuradas.`;
  document.querySelector('#bluegreen-summary').textContent =
    `Activo: ${bluegreenActive}. Preview: ${bluegreenPreview}. Solo la promoción manual cambia el servicio activo.`;
}

async function loadServices() {
  refreshButton.disabled = true;
  servicesMessage.textContent = 'Consultando los servicios…';
  servicesMessage.className = 'service-summary';

  try {
    const response = await fetch('/api/services');
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const result = await response.json();
    servicesElement.replaceChildren(...result.services.map((service) => renderService(service, result.namespace)));
    updateStrategyVersions(result.services);
    document.querySelector('#namespace').textContent = result.namespace;
    const unavailable = result.services.filter((service) => !service.available).length;
    servicesMessage.textContent = unavailable
      ? `${unavailable} de ${result.services.length} servicios no están disponibles; revisa el estado del Rollout.`
      : `Los cinco servicios están disponibles en ${result.namespace}.`;
    servicesMessage.classList.add(unavailable ? 'error' : 'ok');
  } catch (error) {
    servicesMessage.textContent = `No se pudo cargar el estado de los servicios: ${error.message}`;
    servicesMessage.classList.add('error');
  } finally {
    refreshButton.disabled = false;
  }
}

async function loadReplicaInfo() {
  try {
    const response = await fetch('/api/info');
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const info = await response.json();
    document.querySelector('#app-version').textContent = info.version;
    document.querySelector('#pod-name').textContent = info.hostname;
    applyReleaseVariant(info.releaseVariant, info.version);
  } catch (error) {
    document.querySelector('#pod-name').textContent = `no disponible (${error.message})`;
  }
}

function applyReleaseVariant(variant, version) {
  releaseVariant = variant === 'v2' ? 'v2' : 'v1';
  document.body.dataset.release = releaseVariant;
  document.querySelector('#release-pill').textContent = releaseVariant === 'v2'
    ? `MEDIFORO V2 · ACTUALIZADO`
    : `MEDIFORO V1 · BASE`;
  document.querySelector('#v2-feature').hidden = releaseVariant !== 'v2';
  document.querySelector('#app-version').textContent = version;

  if (releaseVariant !== 'v2') {
    showSaved = false;
    document.querySelector('#toggle-saved').textContent = 'Ver guardados';
    document.querySelector('#toggle-saved').setAttribute('aria-pressed', 'false');
  }
  renderDiscussions();
}

function showToast(message) {
  toast.textContent = message;
  toast.classList.add('visible');
  window.clearTimeout(toastTimeout);
  toastTimeout = window.setTimeout(() => toast.classList.remove('visible'), 3200);
}

document.querySelector('#filters').addEventListener('click', (event) => {
  const button = event.target.closest('button[data-category]');
  if (!button) return;
  activeCategory = button.dataset.category;
  document.querySelectorAll('.filter-chip').forEach((chip) => {
    chip.classList.toggle('selected', chip.dataset.category === activeCategory);
  });
  renderDiscussions();
});

document.querySelectorAll('.specialty-row').forEach((button) => {
  button.addEventListener('click', () => {
    activeCategory = button.dataset.specialty;
    document.querySelectorAll('.filter-chip').forEach((chip) => {
      chip.classList.toggle('selected', chip.dataset.category === activeCategory);
    });
    renderDiscussions();
    document.querySelector('#debates').scrollIntoView({ behavior: 'smooth' });
  });
});

document.querySelectorAll('[data-category="Todos"].text-link').forEach((button) => {
  button.addEventListener('click', () => {
    activeCategory = 'Todos';
    document.querySelectorAll('.filter-chip').forEach((chip) => {
      chip.classList.toggle('selected', chip.dataset.category === activeCategory);
    });
    renderDiscussions();
  });
});

document.querySelector('#toggle-saved').addEventListener('click', (event) => {
  showSaved = !showSaved;
  event.currentTarget.textContent = showSaved ? 'Volver al foro' : 'Ver guardados';
  event.currentTarget.setAttribute('aria-pressed', String(showSaved));
  renderDiscussions();
  document.querySelector('#debates').scrollIntoView({ behavior: 'smooth' });
});

searchInput.addEventListener('input', renderDiscussions);
refreshButton.addEventListener('click', loadServices);
document.querySelector('#open-topic').addEventListener('click', () => topicDialog.showModal());
document.querySelector('#close-dialog').addEventListener('click', () => topicDialog.close());
document.querySelector('#cancel-dialog').addEventListener('click', () => topicDialog.close());

topicForm.addEventListener('submit', (event) => {
  event.preventDefault();
  if (!topicForm.reportValidity()) return;

  const title = document.querySelector('#topic-title').value.trim();
  const body = document.querySelector('#topic-body').value.trim();
  if (!title || !body) return;

  discussions.unshift({
    id: Date.now(),
    title,
    category: document.querySelector('#topic-category').value,
    excerpt: body,
    author: 'Tú (sesión demo)',
    role: 'Profesional de salud · ahora',
    initials: 'TÚ',
    avatar: 'blue',
    replies: 0,
    likes: 0
  });
  activeCategory = 'Todos';
  searchInput.value = '';
  document.querySelectorAll('.filter-chip').forEach((chip) => {
    chip.classList.toggle('selected', chip.dataset.category === activeCategory);
  });
  renderDiscussions();
  topicForm.reset();
  topicDialog.close();
  showToast('Debate agregado a esta sesión de demostración.');
});

renderDiscussions();
loadReplicaInfo();
loadServices();
window.setInterval(loadServices, 10000);
