alter table public.settings add column address text;
update public.settings set address='c/o Bee-Line Accounts Services Ltd, Unit 1, Rumbush Farm, Rumbush Lane, Solihull, England, B94 5LW' where id='main';
