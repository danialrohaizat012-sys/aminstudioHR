-- Sick-leave MC can be a PDF from the clinic as well as a photo.
update storage.buckets
   set file_size_limit = 5242880,
       allowed_mime_types = array['image/jpeg', 'image/png', 'application/pdf']
 where id = 'files';
