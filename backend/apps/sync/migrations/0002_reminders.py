from django.db import migrations


class Migration(migrations.Migration):
    dependencies = [("care", "0001_initial"), ("sync", "0001_initial")]

    operations = [
        migrations.RunSQL(
            """
            CREATE TRIGGER odx_reminder AFTER INSERT OR UPDATE OR DELETE ON care_reminder
                FOR EACH ROW EXECUTE FUNCTION odx_change('reminder');
            """,
            "DROP TRIGGER odx_reminder ON care_reminder;",
        ),
    ]
