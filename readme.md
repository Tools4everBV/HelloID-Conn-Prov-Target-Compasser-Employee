# HelloID-Conn-Prov-Target-Compasser-Employee

> [!IMPORTANT]
> This connector has been upgraded to a HelloID PowerShell v2 connector and refactored to meet the latest standards. Please note that it was updated without a working test environment, so we recommend validating it during implementation.

> [!IMPORTANT]
> This repository contains the connector and configuration code only. The implementer is responsible to acquire the connection details such as username, password, certificate, etc. You might even need to sign a contract or agreement with the supplier before implementing this connector. Please contact the client's application manager to coordinate the connector requirements.

<p align="center">
  <img src="https://www.tools4ever.nl/connector-logos/compasser-logo.png">
</p>

## Table of contents

- [HelloID-Conn-Prov-Target-Compasser-Employee](#helloid-conn-prov-target-compasser-employee)
  - [Table of contents](#table-of-contents)
  - [Introduction](#introduction)
  - [Supported features](#supported-features)
  - [Getting started](#getting-started)
    - [HelloID Icon URL](#helloid-icon-url)
    - [Requirements](#requirements)
    - [Connection settings](#connection-settings)
    - [Correlation configuration](#correlation-configuration)
    - [Field mapping](#field-mapping)
    - [Account Reference](#account-reference)
  - [Remarks](#remarks)
    - [Project Ids Mapping Configuration](#project-ids-mapping-configuration)
  - [Development resources](#development-resources)
    - [API endpoints](#api-endpoints)
    - [API documentation](#api-documentation)
  - [Getting help](#getting-help)
  - [HelloID docs](#helloid-docs)

## Introduction

_HelloID-Conn-Prov-Target-Compasser-Employee_ is a _target_ connector. _Compasser-Employee_ provides a set of REST APIs that allow you to programmatically interact with its data.

## Supported features

The following features are available:

| Feature                                   | Supported | Actions                                 | Remarks           |
| ----------------------------------------- | --------- | --------------------------------------- | ----------------- |
| **Account Lifecycle**                     | ✅         | Create, Update, Enable, Disable, Delete |                   |
| **Permissions**                           | ✅         | Retrieve, Grant, Revoke                 | Static or Dynamic |
| **Resources**                             | ❌         | -                                       |                   |
| **Entitlement Import: Accounts**          | ✅         | -                                       |                   |
| **Entitlement Import: Permissions**       | ❌         | -                                       |                   |
| **Governance Reconciliation Resolutions** | ✅         | -                                       |                   |

## Getting started

### HelloID Icon URL
URL of the icon used for the HelloID Provisioning target system.
```
https://raw.githubusercontent.com/Tools4everBV/HelloID-Conn-Prov-Target-Compasser-Employee/refs/heads/main/Icon.png
```

### Requirements
- The Compasser connection settings

### Connection settings

The following settings are required to connect to the API.

| Setting      | Description                            | Mandatory |
| ------------ | -------------------------------------- | --------- |
| clientId     | The clientId to connect to the API     | Yes       |
| clientSecret | The clientSecret to connect to the API | Yes       |
| BaseUrl      | The URL to the API                     | Yes       |

### Correlation configuration

The correlation configuration is used to specify which properties will be used to match an existing account within _Compasser-Employee_ to a person in _HelloID_.

| Setting                   | Value                             |
| ------------------------- | --------------------------------- |
| Enable correlation        | `True`                            |
| Person correlation field  | `PersonContext.Person.ExternalId` |
| Account correlation field | `remote_id`                       |

> [!TIP]
> _For more information on correlation, please refer to our correlation [documentation](https://docs.helloid.com/en/provisioning/target-systems/powershell-v2-target-systems/correlation.html) pages_.

### Field mapping

The field mapping can be imported by using the _fieldMapping.json_ file.

### Account Reference

The account reference is populated with the property `id` property from _Compasser-Employee_

## Remarks
### Project Ids Mapping Configuration
The connector includes a hardcoded mapping between contract properties and Compasser project IDs. This mapping should be customized according to your organization's specific Compasser projects:

```powershell
$projectHashTable = @{
    "Administration" = 1001
    "Sales"          = 2001
    "Development"    = 3001
}
```
Update these mappings in the create.ps1 and update.ps1 scripts to match your Compasser environment.

- Multiple project IDs can be assigned to a single user, based on the contracts in conditions, in combination with the mapping configuration above.


## Development resources

### API endpoints

The following endpoints are used by the connector

| Endpoint                                    | HTTP Method | Description                               |
| ------------------------------------------- | ----------- | ----------------------------------------- |
| /oauth2/token                               | POST        | Obtain OAuth2 bearer token                |
| /oauth2/v1/resource/users                   | GET, POST   | Retrieve and create user information      |
| /oauth2/v1/resource/users/{id}              | GET, PUT    | Retrieve, update and delete specific user |
| /oauth2/v1/resource/users?filter[remote_id] | GET         | Search users by remote_id                 |

### API documentation

- No public API documentation available at the moment.

## Getting help

> [!TIP]
> _For more information on how to configure a HelloID PowerShell connector, please refer to our [documentation](https://docs.helloid.com/en/provisioning/target-systems/powershell-v2-target-systems.html) pages_.

## HelloID docs

The official HelloID documentation can be found at: https://docs.helloid.com/
