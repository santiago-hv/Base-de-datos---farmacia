import { app } from './index.js';

const PUERTO = Number(process.env.PORT || 3000);

app.listen(PUERTO, () => {
  console.log(`Sistema de la cadena de farmacias en http://localhost:${PUERTO}`);
});
